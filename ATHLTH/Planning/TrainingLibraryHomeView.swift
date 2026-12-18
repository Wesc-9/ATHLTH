import Foundation
import Supabase
import SwiftUI
import UIKit

/// A content-first Library for ATHLTH.
/// The Library discovers, creates and organizes reusable training content.
/// It intentionally avoids a 'recently used' feed; the Today tab owns
/// in-progress activity and the Plan tab owns the active training schedule.
/// The same library screen owns ATHLTH and personal content; old "Mine"
/// entry points may still deep-link here without exposing duplicate pages.
enum ATHLTHUnifiedLibraryScope: String, CaseIterable, Identifiable, Hashable {
    case athlth
    case mine
    case favorites
    var id: String { rawValue }
    var title: String {
        switch self {
        case .athlth:
            return "ATHLTH"
        case .mine:
            return ATHLTHLocalization.choose(english: "Mine", norwegian: "Mine")
        case .favorites:
            return ATHLTHLocalization.choose(english: "Favorites", norwegian: "Favoritter")
        }
    }
}

/// Shared, focus-stable search field for library collections. The view's
/// identity stays fixed while text changes, so typing does not dismiss
/// the keyboard or reset the surrounding scroll position.
struct ATHLTHLibrarySearchField: View {
    @Binding var text: String
    let englishPlaceholder: String
    let norwegianPlaceholder: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .accessibilityHidden(true)
            TextField(
                ATHLTHLocalization.choose(
                    english: englishPlaceholder, norwegian: norwegianPlaceholder
                ),
                text: $text
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Clear search", norwegian: "Tøm søk"
                ))
            }
        }
        .padding(12)
        .background(
            ATHLTHPlanDesign.surface,
            in: RoundedRectangle(cornerRadius: 14)
        )
    }
}

struct ATHLTHUnifiedPlansLibraryView: View {
    var onOpenPlan: ((UUID) -> Void)? = nil
    var initialQuery: String = ""
    @State private var scope: ATHLTHUnifiedLibraryScope = .athlth

    init(onOpenPlan: ((UUID) -> Void)? = nil, initialScope: ATHLTHUnifiedLibraryScope = .athlth, initialQuery: String = "") {
        self.onOpenPlan = onOpenPlan
        self.initialQuery = initialQuery
        _scope = State(initialValue: initialScope)
    }

    var body: some View {
        VStack(spacing: 0) {
            ATHLTHLibrarySourcePicker(selection: $scope)
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .accessibilityIdentifier("training-plans-source-filter")

            switch scope {
            case .athlth:
                TrainingPlanLibraryView(initialQuery: initialQuery)
            case .mine:
                MyTrainingPlansLibraryView(onOpenPlan: onOpenPlan, showsFavoritesFilter: false)
            case .favorites:
                LibraryFavoritesView(initialKind: .plan)
            }
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Training plans", norwegian: "Treningsplaner"
        ))
    }
}

struct ATHLTHUnifiedWorkoutsLibraryView: View {
    var onStartRunning: ((RunningWorkoutTemplate) -> Void)? = nil
    var onSelectPlanned: ((PlannedSession) -> Void)? = nil
    var initialCategory: ATHLTHPlannedWorkoutType? = nil
    var activityScope: ATHLTHWorkoutLibraryActivityScope = .all
    var initialQuery: String = ""
    @State private var scope: ATHLTHUnifiedLibraryScope = .athlth

    init(onStartRunning: ((RunningWorkoutTemplate) -> Void)? = nil, onSelectPlanned: ((PlannedSession) -> Void)? = nil, initialCategory: ATHLTHPlannedWorkoutType? = nil, activityScope: ATHLTHWorkoutLibraryActivityScope = .all, initialScope: ATHLTHUnifiedLibraryScope = .athlth, initialQuery: String = "") {
        self.onStartRunning = onStartRunning
        self.onSelectPlanned = onSelectPlanned
        self.initialCategory = initialCategory
        self.activityScope = activityScope
        self.initialQuery = initialQuery
        _scope = State(initialValue: initialScope)
    }

    var body: some View {
        VStack(spacing: 0) {
            ATHLTHLibrarySourcePicker(selection: $scope)
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .accessibilityIdentifier("workouts-source-filter")

            WorkoutTemplateLibraryView(
                onStartRunning: onStartRunning,
                onSelectPlanned: onSelectPlanned,
                initialCategory: initialCategory,
                activityScope: activityScope,
                unifiedScope: scope,
                initialQuery: initialQuery
            )
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Workouts", norwegian: "Treningsøkter"
        ))
    }
}

/// Editorial landing page. Catalogs are opened on demand, never refreshed by the hub.
struct TrainingLibraryHomeView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let onStartRunning: (RunningWorkoutTemplate) -> Void
    var onOpenPlan: ((UUID) -> Void)? = nil
    var onClose: (() -> Void)? = nil

    @State private var showingRecoveryRestPlanner = false
    @State private var query = ""
    @State private var searchExpanded = false
    @State private var hubWidth: CGFloat = 390

    private let ink = ATHLTHPlanDesign.ink
    private let muted = ATHLTHPlanDesign.secondaryInk
    private let gold = ATHLTHPlanDesign.accentInk
    private var cleanQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var categoryLayout: [GridItem] {
        dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : ATHLTHLibraryResponsiveLayout.hubColumns(for: hubWidth)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if searchExpanded || !query.isEmpty {
                    hubSearch
                }
                if cleanQuery.isEmpty {
                    featuredPlan
                    personalSection
                    exploreSection
                } else {
                    ATHLTHLibraryHubSearchResults(query: cleanQuery, onStartRunning: onStartRunning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { hubWidth = $0 }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            // Preserve room for the floating Train tab bar.
            .padding(.bottom, 118)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.always)
        .scrollDismissesKeyboard(.interactively)
        // Match the existing library catalog pull-down search gesture.
        // Observe a threshold rather than every scroll offset.
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top < -28
        } action: { _, isPulling in
            if isPulling { searchExpanded = true }
        }
        .accessibilityAction(named: Text(tr("Show search", "Vis søk"))) {
            searchExpanded = true
        }
        .buttonStyle(.plain)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink {
                    LibraryFavoritesView(onStartRunning: onStartRunning)
                } label: {
                    Image(systemName: "star").foregroundStyle(gold)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(tr("Favorites", "Favoritter"))
                .accessibilityIdentifier("athlth-library-hub-favorites")
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ink)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(tr("Close library", "Lukk bibliotek"))
                    .accessibilityIdentifier("athlth-library-hub-close")
                }
            }
        }
        .sheet(isPresented: $showingRecoveryRestPlanner) {
            NavigationStack {
                ATHLTHRecoveryWellnessLibraryView(onClose: { showingRecoveryRestPlanner = false })
            }
            .presentationDetents([.large])
        }
    }

    private var hubSearch: some View {
        HStack(spacing: 10) {
            ATHLTHLibrarySearchField(text: $query, englishPlaceholder: "Search the library",
                                    norwegianPlaceholder: "Søk i treningsbiblioteket")
                .accessibilityIdentifier("athlth-library-hub-search")
            Button {
                query = ""
                searchExpanded = false
            } label: {
                Text(tr("Cancel", "Avbryt"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(gold)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-library-hub-search-cancel")
        }
    }

    private var featuredPlan: some View {
        NavigationLink {
            destination(.plan)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                LibraryHubArtwork(name: "GoalMountainThumbnail", height: 142)
                VStack(alignment: .leading, spacing: 6) {
                    Text("ATHLTH COLLECTION")
                        .font(.caption2.weight(.semibold))
                        .tracking(2)
                        .foregroundStyle(Color(red: 0.85, green: 0.75, blue: 0.58))
                    Text(tr("Train with purpose.", "Tren med et mål."))
                        .font(.system(.title2, design: .serif).weight(.semibold))
                        .foregroundStyle(.white)
                    HStack(alignment: .firstTextBaseline) {
                        Text(tr("Explore training plans", "Utforsk treningsplaner"))
                            .font(.subheadline)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right").font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white.opacity(0.85))
                }
                .padding(15)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.09, green: 0.15, blue: 0.22))
            .clipShape(RoundedRectangle(cornerRadius: 22))
        }
        .accessibilityIdentifier("athlth-library-hub-featured-plans")
    }

    private var exploreSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(tr("Explore the library", "Utforsk biblioteket"))
            LazyVGrid(columns: categoryLayout, alignment: .leading, spacing: 14) {
                NavigationLink { destination(.workout) } label: {
                    LibraryHubCategoryTile(title: tr("Workouts", "Treningsøkter"),
                        detail: tr("Find your next workout", "Finn din neste økt"),
                        artwork: "ATHLTHStrengthTeam")
                }
                NavigationLink { destination(.exercise) } label: {
                    LibraryHubCategoryTile(title: tr("Exercises", "Øvelser"),
                        detail: tr("Technique and movement", "Teknikk og bevegelse"),
                        artwork: "StrengthQuickHero")
                }
                NavigationLink { destination(.route) } label: {
                    LibraryHubCategoryTile(title: tr("Routes", "Ruter"),
                        detail: tr("Discover new places", "Oppdag nye områder"),
                        artwork: "GoalAdventureThumbnail")
                }
                Button { showingRecoveryRestPlanner = true } label: {
                    LibraryHubCategoryTile(title: tr("Recovery", "Restitusjon"),
                        detail: tr("Restore your balance", "Finn tilbake balansen"),
                        artwork: "GoalRecoveryThumbnail")
                }
                .accessibilityIdentifier("athlth-library-hub-recovery")
            }
        }
    }

    private var personalSection: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            NavigationLink {
                collectionPage(title: tr("My content", "Mitt innhold"), scope: .mine, search: "")
            } label: {
                shortcut(tr("My content", "Mitt innhold"), icon: "folder")
                    .padding(.horizontal, 12)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityIdentifier("athlth-library-hub-my-content")
            NavigationLink {
                ATHLTHUnifiedMarketplaceView()
            } label: {
                shortcut(tr("Marketplace", "Markedsplass"), icon: "storefront")
                    .padding(.horizontal, 12)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityIdentifier("athlth-library-hub-marketplace")
        }
    }

    private func collectionPage(title: String, scope: ATHLTHUnifiedLibraryScope, search: String) -> some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(LibraryFavoriteKind.allCases) { kind in
                    NavigationLink { destination(kind, scope: scope, search: search) } label: {
                        shortcut(kind.title, icon: kind.systemImage)
                            .padding(.horizontal, 12)
                            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            .padding(16)
        }
        .buttonStyle(.plain)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func destination(_ kind: LibraryFavoriteKind, scope: ATHLTHUnifiedLibraryScope = .athlth,
                             search: String = "") -> some View {
        switch kind {
        case .plan:
            ATHLTHStudioLibraryDetailWorkspace {
                ATHLTHUnifiedPlansLibraryView(onOpenPlan: onOpenPlan, initialScope: scope, initialQuery: search)
            }
        case .workout:
            ATHLTHUnifiedWorkoutsLibraryView(onStartRunning: onStartRunning, initialScope: scope, initialQuery: search)
        case .exercise:
            ExerciseLibraryView(source: scope == .mine ? .mine : .library, initialQuery: search)
        case .route:
            ATHLTHStudioLibraryDetailWorkspace {
                RouteLibraryListView(source: scope == .mine ? .mine : .database, initialQuery: search)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(.title2, design: .serif).weight(.semibold))
            .foregroundStyle(ink)
            .accessibilityAddTraits(.isHeader)
    }

    private func shortcut(_ title: String, icon: String, detail: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(gold)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                if let detail { Text(detail).font(.caption).foregroundStyle(muted) }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(muted)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}


/// Advance by raw server rows, even when a whole page is hidden or duplicated.
struct ATHLTHLibraryPageCursor<ID: Hashable> {
    private(set) var offset: Int
    private var seen: Set<ID>
    private var previousPage: [ID] = []

    init(offset: Int = 0, existing: Set<ID> = []) {
        self.offset = offset
        self.seen = existing
    }

    mutating func consume<Row>(_ page: [Row], id: KeyPath<Row, ID>,
                               include: (Row) -> Bool) -> (rows: [Row], hasMore: Bool) {
        let ids = page.map { $0[keyPath: id] }
        let repeated = ids == previousPage
        previousPage = ids
        offset += page.count
        let rows = page.filter { include($0) && seen.insert($0[keyPath: id]).inserted }
        return (rows, !repeated && page.count == ATHLTHLibraryPagination.pageSize)
    }
}

/// Mounted only for a nonempty search. The landing does not instantiate or
/// refresh the catalogs. Public route search reuses the existing catalog RPC.
private struct ATHLTHLibraryHubSearchResults: View {
    let query: String
    let onStartRunning: (RunningWorkoutTemplate) -> Void
    @EnvironmentObject private var library: ExerciseLibraryStore
    @EnvironmentObject private var session: AppSessionStore
    @StateObject private var plans = TrainingPlanLibraryStore()
    @State private var planMatches: [TrainingPlanCatalogEntry] = []
    @State private var workoutMatches: [WorkoutTemplateCatalogEntry] = []
    @State private var runningMatches: [RunningWorkoutTemplate] = []
    @State private var catalogOwner: UUID?
    @State private var personalMatches: [ExerciseLibraryEntry] = []
    @State private var exerciseMatches: [ExerciseLibraryEntry] = []
    @State private var routeMatches: [RouteLibraryEntry] = []
    @State private var resultKey: String?
    @State private var loading = false
    @State private var routeLoading = false
    @State private var routeUnavailable = false
    private let limit = 5
    private var key: String { session.profile.userID.uuidString + "|" + query }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if resultKey != key {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            } else {
                if !planMatches.isEmpty { planSection }
                if !workoutMatches.isEmpty || !runningMatches.isEmpty { workoutSection }
                if !personalMatches.isEmpty { exerciseSection(personalMatches, personal: true) }
                if !exerciseMatches.isEmpty { exerciseSection(exerciseMatches, personal: false) }
                if !routeMatches.isEmpty || routeLoading || routeUnavailable { routeSection }
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if planMatches.isEmpty && workoutMatches.isEmpty && runningMatches.isEmpty &&
                            personalMatches.isEmpty && exerciseMatches.isEmpty && routeMatches.isEmpty && !routeLoading && !routeUnavailable {
                    ContentUnavailableView(tr("No results", "Ingen treff"),
                        systemImage: "magnifyingglass",
                        description: Text(tr("Try another search term.", "Prøv et annet søkeord.")))
                }
            }
        }
        .task(id: key) { await search(query: query, key: key) }
        // Catalog loading belongs to the search session, not each keystroke.
        .task(id: session.profile.userID) {
            let owner = session.profile.userID
            catalogOwner = nil
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            async let planRefresh: Void = plans.refresh()
            async let workoutRefresh: Void = WorkoutTemplateCatalogStore.shared.refresh()
            async let exerciseRefresh: Void = library.refresh()
            _ = await (planRefresh, workoutRefresh, exerciseRefresh)
            guard !Task.isCancelled, session.profile.userID == owner else { return }
            catalogOwner = owner
        }
        .onChange(of: catalogOwner) { _, owner in
            guard owner == session.profile.userID, resultKey == key else { return }
            projectLocal(query)
            loading = false
        }
        .accessibilityIdentifier("athlth-library-hub-results")
    }

    private var planSection: some View {
        section(tr("Training plans", "Treningsplaner"), count: planMatches.count) {
            ATHLTHStudioLibraryDetailWorkspace { ATHLTHUnifiedPlansLibraryView(initialQuery: query) }
        } rows: {
            ForEach(planMatches.prefix(limit)) { entry in
                NavigationLink { TrainingPlanCatalogDetailView(entry: entry) } label: {
                    resultRow(entry.title, detail: "\(entry.durationWeeks) " + tr("weeks", "uker"), icon: "calendar")
                }
            }
        }
    }

    private var workoutSection: some View {
        section(tr("Workouts", "Treningsøkter"), count: workoutMatches.count + runningMatches.count) {
            ATHLTHUnifiedWorkoutsLibraryView(onStartRunning: onStartRunning, initialQuery: query)
        } rows: {
            ForEach(workoutMatches.prefix(limit)) { entry in
                NavigationLink { WorkoutTemplateDetailView(entry: entry) } label: {
                    resultRow(entry.title, detail: entry.localizedCategoryTitle, icon: entry.systemImage)
                }
            }
            ForEach(runningMatches.prefix(max(0, limit - workoutMatches.count))) { entry in
                NavigationLink {
                    RunningWorkoutDetailView(workout: entry, selectionTitle: nil, onSelect: nil, onStart: onStartRunning)
                } label: {
                    resultRow(entry.title, detail: tr("Running", "Løping"), icon: "figure.run")
                }
            }
        }
    }

    private func exerciseSection(_ matches: [ExerciseLibraryEntry], personal: Bool) -> some View {
        section(personal ? tr("My exercises", "Mine øvelser") : tr("Exercises", "Øvelser"), count: matches.count) {
            ExerciseLibraryView(source: personal ? .mine : .library, initialQuery: query)
        } rows: {
            ForEach(matches.prefix(limit)) { entry in
                NavigationLink { ExerciseDetailView(entry: entry, selectionTitle: nil, onSelect: nil) } label: {
                    resultRow(library.localizedExerciseName(entry), detail: "", icon: "dumbbell")
                }
            }
        }
    }

    private var routeSection: some View {
        section(tr("Routes", "Ruter"), count: routeMatches.count) {
            ATHLTHStudioLibraryDetailWorkspace { RouteLibraryListView(source: .database, initialQuery: query) }
        } rows: {
            ForEach(routeMatches.prefix(limit)) { entry in
                NavigationLink { RouteLibraryDetailLoader(routeID: entry.id, sourceType: "public_trail") } label: {
                    resultRow(entry.title, detail: entry.distanceKilometers.formatted(.number.precision(.fractionLength(0...1))) + " km", icon: "map")
                }
            }
            if routeLoading { ProgressView().frame(maxWidth: .infinity, minHeight: 44) }
            if routeUnavailable {
                NavigationLink { RouteLibraryListView(source: .database, initialQuery: query) } label: {
                    resultRow(tr("Search routes", "Søk i ruter"),
                              detail: tr("Route search is temporarily unavailable.", "Rutesøk er midlertidig utilgjengelig."), icon: "map")
                }
            }
        }
    }

    private func section<More: View, Rows: View>(_ title: String, count: Int,
        @ViewBuilder more: () -> More, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                if count > limit {
                    NavigationLink(destination: more()) {
                        Text(tr("See all", "Se alle")).font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk).frame(minHeight: 44)
                    }
                }
            }
            VStack(spacing: 2, content: rows).padding(.horizontal, 12)
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 15))
        }
    }

    private func resultRow(_ title: String, detail: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk) }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk).accessibilityHidden(true)
        }
        .padding(.vertical, 6).frame(minHeight: 48).contentShape(Rectangle())
    }

    @MainActor
    private func projectLocal(_ query: String) {
        let needle = ATHLTHWorkoutSearch.normalized(query)
        guard !needle.isEmpty else {
            planMatches = []; workoutMatches = []; runningMatches = []; personalMatches = []; exerciseMatches = []
            return
        }
        planMatches = plans.entries.filter {
            ATHLTHWorkoutSearch.matches(query, texts: [$0.title, $0.summary, $0.goal,
                $0.level, $0.categoryTitle, $0.tags.joined(separator: " ")])
        }.sorted { rank($0.title, before: $1.title, needle: needle) }
        let catalog = WorkoutTemplateCatalogStore.shared
        workoutMatches = catalog.entries.filter { catalog.matchesSearch($0, normalizedNeedle: needle) }
            .sorted { rank($0.title, before: $1.title, needle: needle) }
        let existingTitles = Set(workoutMatches.map { ATHLTHWorkoutSearch.normalized($0.title) })
        runningMatches = RunningWorkoutLibraryStore.builtInTemplates.filter {
            !existingTitles.contains(ATHLTHWorkoutSearch.normalized($0.title)) &&
                ATHLTHWorkoutSearch.matches(query, texts: [$0.title])
        }.sorted { rank($0.title, before: $1.title, needle: needle) }
        let matches = library.search(query: query)
        personalMatches = matches.filter { $0.source == .custom }
        exerciseMatches = matches.filter { $0.source != .custom }
    }

    private func rank(_ lhs: String, before rhs: String, needle: String) -> Bool {
        func score(_ title: String) -> Int {
            let normalized = ATHLTHWorkoutSearch.normalized(title)
            if normalized == needle { return 0 }
            if normalized.hasPrefix(needle) { return 1 }
            if normalized.contains(needle) { return 2 }
            return 3
        }
        let left = score(lhs), right = score(rhs)
        return left == right ? lhs.localizedStandardCompare(rhs) == .orderedAscending : left < right
    }

    @MainActor
    private func search(query: String, key requestKey: String) async {
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        guard !Task.isCancelled, requestKey == key else { return }
        routeMatches = []; routeUnavailable = false; routeLoading = true
        loading = catalogOwner != session.profile.userID
        projectLocal(query)
        resultKey = requestKey
        var cursor = ATHLTHLibraryPageCursor<UUID>()
        do {
            while routeMatches.count <= limit {
                try Task.checkCancellation()
                let params = RouteCatalogSearchParameters(
                    p_query: String(query.prefix(200)), p_sort: "Name A–Z",
                    p_length: 0, p_latitude: nil, p_longitude: nil, p_offset: cursor.offset,
                    p_friends_only: false, p_min_length: 0, p_max_length: 1000)
                let page: [RouteLibraryEntry] = try await SupabaseEnvironment.client
                    .rpc("search_athlth_route_library", params: params).execute().value
                guard !Task.isCancelled, requestKey == key else { return }
                let batch = cursor.consume(page, id: \.id) { $0.isPublicTrail }
                // One extra result enables "See all" without loading the full catalog.
                let remaining = limit + 1 - routeMatches.count
                routeMatches.append(contentsOf: batch.rows.prefix(remaining))
                if !batch.hasMore { break }
            }
        } catch {
            if !Task.isCancelled, requestKey == key { routeUnavailable = true }
        }
        if !Task.isCancelled, requestKey == key { routeLoading = false }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

/// Marketplace uses the same account-scoped display preference and lightweight
/// paged library layout. It never loads private training backup documents.
enum ATHLTHMarketplaceKind: String, CaseIterable, Codable, Identifiable {
    case all, plan, workout, exercise, route, recovery

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return tr("All", "Alle")
        case .plan: return tr("Training plans", "Treningsplaner")
        case .workout: return tr("Workouts", "Treningsøkter")
        case .exercise: return tr("Exercises", "Øvelser")
        case .route: return tr("Routes", "Ruter")
        case .recovery: return tr("Recovery", "Restitusjon")
        }
    }
    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .plan: return "calendar"
        case .workout: return "figure.run"
        case .exercise: return "dumbbell"
        case .route: return "map"
        case .recovery: return "leaf"
        }
    }
    static func workoutKind(_ workout: PlannedSession) -> Self {
        ATHLTHPlannedWorkoutType.mobility.matches(workout) ? .recovery : .workout
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

private enum ATHLTHMarketplaceScope: String, CaseIterable, Identifiable {
    case all, publicOnly = "public", friends
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return ATHLTHLocalization.choose(english: "All access", norwegian: "Alle")
        case .publicOnly: return ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
        case .friends: return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        }
    }
}

private enum ATHLTHMarketplaceSort: String, CaseIterable, Identifiable {
    case name, downloads, newest, rating, weekly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .weekly: return ATHLTHLocalization.choose(english: "Popular this week", norwegian: "Populært denne uken")
        case .name: return ATHLTHLocalization.choose(english: "Name A–Z", norwegian: "Navn A–Å")
        case .downloads: return ATHLTHLocalization.choose(english: "Most downloaded", norwegian: "Mest nedlastet")
        case .newest: return ATHLTHLocalization.choose(english: "Newest", norwegian: "Nyeste")
        case .rating: return ATHLTHLocalization.choose(english: "Top rated", norwegian: "Best vurdert")
        }
    }
}

private enum ATHLTHMarketplaceGoal: String, CaseIterable, Identifiable {
    case fitness, strength, hypertrophy, endurance, mobility, recovery
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fitness: return ATHLTHLocalization.choose(english: "General fitness", norwegian: "Bedre form")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .hypertrophy: return ATHLTHLocalization.choose(english: "Muscle growth", norwegian: "Muskelvekst")
        case .endurance: return ATHLTHLocalization.choose(english: "Endurance", norwegian: "Utholdenhet")
        case .mobility: return ATHLTHLocalization.choose(english: "Mobility", norwegian: "Mobilitet")
        case .recovery: return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Restitusjon")
        }
    }
}

private enum ATHLTHMarketplaceLevel: String, CaseIterable, Identifiable {
    case beginner, intermediate, advanced
    var id: String { rawValue }
    var title: String {
        switch self {
        case .beginner: return ATHLTHLocalization.choose(english: "Beginner", norwegian: "Nybegynner")
        case .intermediate: return ATHLTHLocalization.choose(english: "Intermediate", norwegian: "Middels")
        case .advanced: return ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert")
        }
    }
}

private enum ATHLTHMarketplaceDuration: String, CaseIterable, Identifiable {
    case short, medium, long
    var id: String { rawValue }
    func title(plan: Bool) -> String {
        switch self {
        case .short: return plan ? ATHLTHLocalization.choose(english: "1–4 weeks", norwegian: "1–4 uker") : ATHLTHLocalization.choose(english: "Under 30 min", norwegian: "Under 30 min")
        case .medium: return plan ? ATHLTHLocalization.choose(english: "5–8 weeks", norwegian: "5–8 uker") : "30–60 min"
        case .long: return plan ? ATHLTHLocalization.choose(english: "9+ weeks", norwegian: "9+ uker") : ATHLTHLocalization.choose(english: "Over 60 min", norwegian: "Over 60 min")
        }
    }
}

private struct ATHLTHMarketplaceInteractionParams: Encodable {
    let p_source: String
    let p_id: UUID
    let p_rating: Int?
    let p_download: Bool
    let p_revision: Int?
}

private struct ATHLTHMarketplaceListing: Decodable, Identifiable {
    let itemID: UUID
    let ownerID: UUID
    let kind: ATHLTHMarketplaceKind
    let sourceType: String
    let title: String
    let summary: String
    let creatorUsername: String
    let visibility: String
    let downloadCount: Int
    let ratingCount: Int
    let averageRating: Double?
    let hasUpdate: Bool
    let reviewVersion: Int
    var id: String { sourceType + "|" + itemID.uuidString }
    enum CodingKeys: String, CodingKey {
        case itemID = "id", ownerID = "owner_id", sourceType = "source_type"
        case creatorUsername = "creator_username"
        case kind, title, summary, visibility
        case downloadCount = "download_count", ratingCount = "rating_count", averageRating = "average_rating"
        case hasUpdate = "has_update"
        case reviewVersion = "review_version"
    }
}

/// Only an opaque source ID is stored in a message. The recipient opens the
/// current listing through authenticated marketplace access rules.
struct ATHLTHMarketplaceMessageReference: Codable, Hashable {
    let sourceType: String
    let itemID: UUID
}

struct ATHLTHMarketplaceMessageReferenceView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    let reference: ATHLTHMarketplaceMessageReference
    @State private var listing: ATHLTHMarketplaceListing?
    @State private var loaded = false
    var body: some View {
        Group {
            if let listing, !social.isMarketplaceCreatorBlocked(listing.ownerID) {
                ATHLTHMarketplaceDetailView(item: listing)
            } else if loaded {
                ContentUnavailableView("Innholdet er ikke tilgjengelig", systemImage: "lock")
            } else {
                ProgressView()
            }
        }
        .task(id: session.profile.userID) {
            listing = nil; loaded = false
            let owner = session.profile.userID
            guard session.signedIn else { loaded = true; return }
            do {
                let rows: [ATHLTHMarketplaceListing] = try await SupabaseEnvironment.client
                    .rpc("search_athlth_library_marketplace_v6", params: ATHLTHMarketplaceLookup(p_item: reference.itemID, p_source: reference.sourceType)).execute().value
                guard !Task.isCancelled, owner == session.profile.userID else { return }
                listing = rows.first
            } catch { }
            if owner == session.profile.userID && !Task.isCancelled { loaded = true }
        }
    }
}

private struct ATHLTHMarketplaceLookup: Encodable {
    let p_item: UUID
    let p_source: String
}

private struct ATHLTHMarketplaceSearchParams: Encodable {
    let p_kind: String
    let p_scope: String
    let p_query: String
    let p_offset: Int
    let p_activity: String
    let p_muscle: String
    let p_sort: String
    let p_creator: UUID?
    let p_length: String
    let p_surface: String
    let p_shape: String
    let p_favorites: Bool
    let p_goal: String
    let p_level: String
    let p_duration: String
    let p_updates: Bool
    var p_item: UUID? = nil
    var p_source: String = ""
}

struct ATHLTHUnifiedMarketplaceView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var kind: ATHLTHMarketplaceKind
    private let exerciseOnly: Bool
    private let creatorID: UUID?
    private let creatorName: String?
    @State private var routeCriteria = ATHLTHRouteBrowseCriteria()
    @State private var routeRange = 0
    @EnvironmentObject private var social: SocialStore
    @State private var scope: ATHLTHMarketplaceScope = .all
    @State private var favoritesOnly = false
    @State private var updatesOnly = false
    @State private var goal: ATHLTHMarketplaceGoal?
    @State private var level: ATHLTHMarketplaceLevel?
    @State private var duration: ATHLTHMarketplaceDuration?
    @State private var activity = ""
    @State private var muscle: ExerciseMuscleGroup?
    @State private var sort: ATHLTHMarketplaceSort = .name
    @State private var query = ""
    @State private var mode: ATHLTHLibraryDisplayMode = .list
    @State private var width: CGFloat = 390
    @State private var listings: [ATHLTHMarketplaceListing] = []
    @State private var loadedKey: String?
    @State private var requestID = UUID()
    @State private var listingGeneration = UUID()
    @State private var loading = false
    @State private var hasMore = false
    @State private var error: String?
    @State private var showingPublications = false
    @State private var revision = 0
    @State private var nextOffset = 0
    @State private var seenVersions: [String: Int] = [:]
    @State private var refreshTokens: [String: UUID] = [:]
    @State private var showingBlockConfirmation = false

    init(exerciseOnly: Bool = false, creatorID: UUID? = nil, creatorName: String? = nil) {
        self.exerciseOnly = exerciseOnly
        self.creatorID = creatorID
        self.creatorName = creatorName
        _kind = State(initialValue: exerciseOnly ? .exercise : .all)
    }

    private var key: String {
        "\(session.profile.userID)|\(session.signedIn)|\(kind.rawValue)|\(scope.rawValue)|\(activity)|\(muscle?.rawValue ?? "")|\(sort.rawValue)|\(query)|\(revision)|\(routeCriteria.key)|\(creatorID?.uuidString ?? "")|\(favoritesOnly)|\(updatesOnly)|\(goal?.rawValue ?? "")|\(level?.rawValue ?? "")|\(duration?.rawValue ?? "")"
    }
    private var columns: [GridItem] {
        ATHLTHLibraryGridColumns.make(mode: mode, width: width, reservedHorizontalSpace: 32,
                                      accessibilityText: dynamicTypeSize.isAccessibilitySize,
                                      preferredMinimumCardWidth: 140)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ATHLTHLibrarySearchField(text: $query,
                englishPlaceholder: "Search titles, creators and content",
                norwegianPlaceholder: "Søk etter navn, skaper og innhold")
            if !exerciseOnly { categoryFilters }
            dependentFilters
            trainingFilters
            HStack(spacing: 8) {
                if !exerciseOnly && creatorID == nil {
                    Button { updatesOnly.toggle(); kind = .all; activity = ""; muscle = nil; goal = nil; level = nil; duration = nil; routeCriteria = ATHLTHRouteBrowseCriteria() } label: {
                        Image(systemName: updatesOnly ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath.circle")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Updates", "Oppdateringer"))
                    .accessibilityAddTraits(updatesOnly ? .isSelected : [])
                }
                Button { favoritesOnly.toggle() } label: {
                    Image(systemName: favoritesOnly ? "star.fill" : "star")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Favorites", "Favoritter"))
                .accessibilityAddTraits(favoritesOnly ? .isSelected : [])
                Menu {
                    ForEach(ATHLTHMarketplaceScope.allCases) { item in
                        Button {
                            scope = item
                        } label: {
                            Label(item.title, systemImage: scope == item ? "checkmark" : "person.2")
                        }
                    }
                } label: {
                    Label(scope.title, systemImage: "line.3.horizontal.decrease.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(minHeight: 44)
                }
                Spacer(minLength: 4)
                Menu {
                    ForEach(ATHLTHMarketplaceSort.allCases) { item in
                        Button {
                            sort = item
                        } label: {
                            Label(item.title, systemImage: sort == item ? "checkmark" : "arrow.up.arrow.down")
                        }
                    }
                } label: {
                    Label(sort.title, systemImage: "arrow.up.arrow.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(minHeight: 44)
                }
                ATHLTHLibraryDisplayPicker(selection: $mode)
            }
            if let creatorID, social.isMarketplaceCreatorBlocked(creatorID) {
                ContentUnavailableView(tr("Content unavailable", "Innholdet er ikke tilgjengelig"), systemImage: "lock")
            } else if !session.signedIn {
                ContentUnavailableView(tr("Sign in to browse", "Logg inn for å se markedsplassen"),
                                       systemImage: "person.crop.circle")
            } else {
                results
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(creatorName.map { "@" + $0 } ?? tr("Marketplace", "Markedsplass"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let creatorID, creatorID != session.profile.userID, !social.isMarketplaceCreatorBlocked(creatorID) {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(tr("Block user", "Blokker bruker"), systemImage: "hand.raised", role: .destructive) { showingBlockConfirmation = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            if !exerciseOnly && creatorID == nil {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingPublications = true } label: {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(tr("Manage publications", "Mine publiseringer"))
                .disabled(!session.signedIn)
            }
            }
        }
        .confirmationDialog(tr("Block user?", "Blokkere bruker?"), isPresented: $showingBlockConfirmation, titleVisibility: .visible) {
            Button(tr("Block", "Blokker"), role: .destructive) {
                if let creatorID { Task { if await social.block(creatorID) { listings = []; revision += 1 } } }
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        }
        .sheet(isPresented: $showingPublications, onDismiss: { revision += 1 }) {
            NavigationStack { ATHLTHMarketplacePublishView() }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .task(id: session.profile.userID) {
            mode = .load(userID: session.profile.userID)
            seenVersions = ATHLTHMarketplaceExerciseSeen.load(userID: session.profile.userID)
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthMarketplaceExerciseSeen)) { note in
            if note.object as? UUID == session.profile.userID { seenVersions = ATHLTHMarketplaceExerciseSeen.load(userID: session.profile.userID) }
        }
        .onChange(of: mode) { _, value in value.save(userID: session.profile.userID) }
        .task(id: key) {
            guard session.signedIn else { listings = []; loadedKey = nil; return }
            guard loadedKey != key || (listings.isEmpty && error != nil) else { return }
            await load(reset: true)
        }
        .onChange(of: session.profile.userID) { _, _ in showingPublications = false }
    }

    private var categoryFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(ATHLTHMarketplaceKind.allCases) { item in
                    Button {
                        kind = kind == item ? .all : item
                        activity = ""
                        muscle = nil
                        routeCriteria = ATHLTHRouteBrowseCriteria()
                        goal = nil; level = nil; duration = nil
                    } label: {
                        Text(item.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(kind == item ? Color.white : ATHLTHPlanDesign.ink)
                            .padding(.horizontal, 13)
                            .frame(minHeight: 38)
                            .background(kind == item ? ATHLTHTheme.accentDeep : ATHLTHPlanDesign.surface,
                                        in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(kind == item ? .isSelected : [])
                }
            }
        }
        .accessibilityIdentifier("athlth-marketplace-category-filter")
    }

    private struct ActivityOption: Identifiable {
        let key: String
        let title: String
        var id: String { key }
    }

    private var activityOptions: [ActivityOption] {
        if kind == .exercise {
            return ATHLTHExerciseActivity.allCases.map { ActivityOption(key: $0.rawValue, title: $0.title) }
        }
        if kind == .workout {
            return ATHLTHPlannedWorkoutType.defaultOrder.map { ActivityOption(key: $0.rawValue, title: $0.title) }
        }
        return []
    }

    @ViewBuilder
    private var dependentFilters: some View {
        if kind == .route {
            ATHLTHRouteInlineFilters(criteria: $routeCriteria, friendsOnly: nil,
                rangeOption: $routeRange, rangeTitle: "", allowsCustomRange: false, editRange: {})
        } else if !activityOptions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(activityOptions) { option in
                        filterChip(option.title, selected: activity == option.key) {
                            activity = activity == option.key ? "" : option.key
                            muscle = nil
                        }
                    }
                    if kind == .exercise && activity == "strength" {
                        ForEach(ExerciseMuscleGroup.allCases) { group in
                            filterChip(group.title, selected: muscle == group) {
                                muscle = muscle == group ? nil : group
                            }
                        }
                    }
                }
            }
            .accessibilityIdentifier("athlth-marketplace-dependent-filters")
        }
    }

    @ViewBuilder private var trainingFilters: some View {
        if kind == .plan || kind == .workout || kind == .recovery {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        Button(tr("All goals", "Alle mål")) { goal = nil }
                        ForEach(ATHLTHMarketplaceGoal.allCases) { option in
                            Button(option.title) { goal = goal == option ? nil : option }
                        }
                    } label: {
                        Label(goal?.title ?? tr("Goal", "Mål"), systemImage: "target")
                            .athlthLibraryFilterChrome(selected: goal != nil)
                    }
                    Menu {
                        Button(tr("All levels", "Alle nivåer")) { level = nil }
                        ForEach(ATHLTHMarketplaceLevel.allCases) { option in
                            Button(option.title) { level = level == option ? nil : option }
                        }
                    } label: {
                        Label(level?.title ?? tr("Level", "Nivå"), systemImage: "chart.bar")
                            .athlthLibraryFilterChrome(selected: level != nil)
                    }
                    Menu {
                        Button(tr("Any duration", "All varighet")) { duration = nil }
                        ForEach(ATHLTHMarketplaceDuration.allCases) { option in
                            Button(option.title(plan: kind == .plan)) { duration = duration == option ? nil : option }
                        }
                    } label: {
                        Label(duration?.title(plan: kind == .plan) ?? tr("Duration", "Varighet"), systemImage: "clock")
                            .athlthLibraryFilterChrome(selected: duration != nil)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func filterChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if selected { Image(systemName: "xmark").font(.caption2.weight(.semibold)) }
            }
            .athlthLibraryFilterChrome(selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if loadedKey != key || (loading && listings.isEmpty) {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 150)
                } else {
                    if let error {
                        Text(error).font(.caption).foregroundStyle(.secondary)
                        Button(tr("Try again", "Prøv igjen")) { revision += 1 }
                    }
                    if listings.isEmpty && error == nil && !loading {
                        ContentUnavailableView(tr("No matching content", "Fant ikke delt innhold"),
                            systemImage: kind.symbol,
                            description: Text(tr("Try a different category or search.",
                                                 "Prøv en annen kategori eller et annet søk.")))
                    }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(listings.filter { item in !social.isMarketplaceCreatorBlocked(item.ownerID) }) { item in
                            VStack(alignment: .leading, spacing: 0) {
                                NavigationLink {
                                    ATHLTHStudioLibraryDetailWorkspace {
                                        ATHLTHMarketplaceDetailView(item: item)
                                    }
                                } label: {
                                    ATHLTHMarketplaceTile(item: item, mode: mode,
                                        unseenExerciseVersion: item.kind == .exercise && item.reviewVersion > (seenVersions[item.itemID.uuidString] ?? 1))
                                }
                                .buttonStyle(.plain)
                                if !item.creatorUsername.isEmpty {
                                    NavigationLink {
                                        FriendProfileView(userID: item.ownerID)
                                    } label: {
                                        Text("@" + item.creatorUsername)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                            .padding(.horizontal, 12)
                                            .padding(.bottom, 9)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 17))
                        }
                    }
                    if hasMore {
                        Button {
                            Task { await load(reset: false) }
                        } label: {
                            if loading { ProgressView() }
                            else { Text(tr("Show more", "Vis flere")) }
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                        .disabled(loading)
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await load(reset: true) }
        .onReceive(NotificationCenter.default.publisher(for: .athlthMarketplaceInteractionDidChange)) { note in
            guard note.object as? UUID == session.profile.userID,
                  let id = note.userInfo?["listingID"] as? String,
                  let item = listings.first(where: { $0.id == id }) else { return }
            if let favorite = note.userInfo?["favorite"] as? Bool {
                if favoritesOnly && !favorite { removeListing(id) }
                return
            }
            Task { await refreshListing(item) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthMarketplaceBlockDidChange)) { _ in
            listings = []; loadedKey = nil; revision += 1
        }
    }

    private func searchParams(offset: Int) -> ATHLTHMarketplaceSearchParams {
        ATHLTHMarketplaceSearchParams(p_kind: kind.rawValue, p_scope: scope.rawValue,
            p_query: String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)), p_offset: offset,
            p_activity: activity, p_muscle: muscle?.rawValue ?? "", p_sort: sort.rawValue,
            p_creator: creatorID, p_length: routeCriteria.length?.rawValue ?? "",
            p_surface: routeCriteria.surface?.rawValue ?? "", p_shape: routeCriteria.direction?.rawValue ?? "",
            p_favorites: favoritesOnly, p_goal: goal?.rawValue ?? "", p_level: level?.rawValue ?? "",
            p_duration: duration?.rawValue ?? "", p_updates: updatesOnly)
    }

    private func removeListing(_ id: String) {
        guard let index = listings.firstIndex(where: { $0.id == id }) else { return }
        listings.remove(at: index)
        nextOffset = max(0, nextOffset - 1)
    }

    // Preserve the loaded pages and scroll anchor. Recheck the affected row
    // against the same filters, including "Updates", after the server write.
    @MainActor private func refreshListing(_ item: ATHLTHMarketplaceListing) async {
        guard !Task.isCancelled, session.signedIn, loadedKey == key else { return }
        let generation = listingGeneration
        let scopeKey = key
        let token = UUID()
        refreshTokens[item.id] = token
        defer { if refreshTokens[item.id] == token { refreshTokens[item.id] = nil } }
        var params = searchParams(offset: 0)
        params.p_item = item.itemID
        params.p_source = item.sourceType
        do {
            let rows: [ATHLTHMarketplaceListing] = try await SupabaseEnvironment.client
                .rpc("search_athlth_library_marketplace_v6", params: params).execute().value
            guard !Task.isCancelled, key == scopeKey, loadedKey == scopeKey,
                  listingGeneration == generation, refreshTokens[item.id] == token,
                  let index = listings.firstIndex(where: { $0.id == item.id }) else { return }
            guard let row = rows.first, row.id == item.id else { removeListing(item.id); return }
            listings[index] = row
            if sort == .downloads {
                listings.sort { $0.downloadCount > $1.downloadCount }
            } else if sort == .rating {
                listings.sort {
                    let left = $0.averageRating ?? 0
                    let right = $1.averageRating ?? 0
                    return left == right ? $0.ratingCount > $1.ratingCount : left > right
                }
            }
        } catch {
            if !Task.isCancelled && key == scopeKey && listingGeneration == generation
                && refreshTokens[item.id] == token && loadedKey == scopeKey {
                self.error = tr("Pull to refresh the list.", "Dra ned for å oppdatere listen.")
            }
        }
    }

    @MainActor
    private func load(reset: Bool) async {
        let requestKey = key
        let owner = session.profile.userID
        guard !Task.isCancelled, session.signedIn, reset || (!loading && hasMore && loadedKey == requestKey) else { return }
        let token = UUID()
        requestID = token
        if reset {
            listingGeneration = UUID()
            refreshTokens.removeAll()
            listings = []
            hasMore = false
            loadedKey = nil
            nextOffset = 0
        }
        loading = true
        error = nil
        defer { if requestID == token { loading = false } }
        do {
            if reset { try await Task.sleep(for: .milliseconds(200)) }
            var cursor = ATHLTHLibraryPageCursor(offset: nextOffset, existing: Set(listings.map(\.id)))
            while !Task.isCancelled {
                let offset = cursor.offset
                let params = searchParams(offset: offset)
                let fetched: [ATHLTHMarketplaceListing] = try await SupabaseEnvironment.client
                    .rpc("search_athlth_library_marketplace_v6", params: params).execute().value
                guard !Task.isCancelled, requestID == token, key == requestKey,
                      session.signedIn, session.profile.userID == owner else { return }
                // Removing a favorite or an updated listing moves the page boundary.
                if nextOffset != offset {
                    cursor = ATHLTHLibraryPageCursor(offset: nextOffset, existing: Set(listings.map(\.id)))
                    continue
                }
                let batch = cursor.consume(fetched, id: \.id) { !social.isMarketplaceCreatorBlocked($0.ownerID) }
                nextOffset = cursor.offset
                hasMore = batch.hasMore
                if batch.rows.isEmpty && hasMore { continue }
                if !batch.rows.isEmpty { listings.append(contentsOf: batch.rows) }
                loadedKey = requestKey
                return
            }
        } catch {
            guard !Task.isCancelled, requestID == token, key == requestKey else { return }
            loadedKey = requestKey
            self.error = tr("Could not load the marketplace.", "Kunne ikke laste markedsplassen.")
        }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

@MainActor enum ATHLTHMarketplaceExerciseSeen {
    static func load(userID: UUID) -> [String: Int] {
        AccountLocalStorage.read([String: Int].self, name: "marketplace-exercise-seen.v1", userID: userID) ?? [:]
    }
    static func mark(_ id: UUID, revision: Int, userID: UUID) {
        var versions = load(userID: userID)
        guard revision > (versions[id.uuidString] ?? 0) else { return }
        versions[id.uuidString] = revision
        AccountLocalStorage.write(versions, name: "marketplace-exercise-seen.v1", userID: userID)
        NotificationCenter.default.post(name: .athlthMarketplaceExerciseSeen, object: userID)
    }
}

extension Notification.Name {
    static let athlthMarketplaceExerciseSeen = Notification.Name("athlth.marketplace.exercise.seen")
    static let athlthMarketplaceInteractionDidChange = Notification.Name("athlth.marketplace.interaction.changed")
    static let athlthMarketplaceBlockDidChange = Notification.Name("athlth.marketplace.block.changed")
}

private struct ATHLTHMarketplaceTile: View {
    let item: ATHLTHMarketplaceListing
    let mode: ATHLTHLibraryDisplayMode
    var unseenExerciseVersion = false
    private var scopeText: String {
        item.visibility == "friends"
            ? ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
            : ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
    }
    private var author: String {
        item.creatorUsername.isEmpty
            ? ATHLTHLocalization.choose(english: "ATHLTH athlete", norwegian: "ATHLTH-utøver")
            : "@" + item.creatorUsername
    }
    private var icon: some View {
        Image(systemName: item.kind.symbol)
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .frame(width: 44, height: 44)
            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
    private var textContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(item.title).font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink).lineLimit(2)
            HStack(spacing: 5) {
                Text(item.kind.title)
                if item.kind == .exercise {
                    Text("v\(item.reviewVersion)")
                    if unseenExerciseVersion {
                        Circle().fill(Color.yellow).frame(width: 7, height: 7)
                            .accessibilityLabel(ATHLTHLocalization.choose(english: "New version", norwegian: "Ny versjon"))
                    }
                }
            }
            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(2)
            if !item.summary.isEmpty {
                Text(item.summary).font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(2)
            }
            if item.hasUpdate && !(item.kind == .exercise && unseenExerciseVersion) {
                Label(ATHLTHLocalization.choose(english: "Update available", norwegian: "Ny versjon tilgjengelig"),
                      systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            HStack(spacing: 10) {
                Label("\(item.downloadCount)", systemImage: "arrow.down.to.line")
                if let rating = item.averageRating, item.ratingCount > 0 {
                    Label(rating.formatted(.number.precision(.fractionLength(1))) + " (\(item.ratingCount))",
                          systemImage: "star.fill")
                } else {
                    Label(ATHLTHLocalization.choose(english: "New", norwegian: "Ny"), systemImage: "star")
                }
            }
            .font(.caption2)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Label(scopeText, systemImage: item.visibility == "friends" ? "person.2" : "globe")
                .font(.caption2.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    var body: some View {
        Group {
            if mode == .grid {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { icon; Spacer(minLength: 0); Image(systemName: "arrow.up.right").font(.caption) }
                    textContent
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 145, alignment: .topLeading)
            } else {
                HStack(alignment: .center, spacing: 11) {
                    icon
                    textContent
                    Image(systemName: "chevron.right").font(.caption)
                }
                .frame(minHeight: 64)
            }
        }
        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        .padding(12)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 17))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct ATHLTHMarketplacePayload: Decodable {
    let payload: String
    let revision: Int
}
private struct ATHLTHMarketplaceSocialPlan: Decodable {
    let plan: TrainingPlan
}

private struct ATHLTHMarketplaceDetailView: View {
    @EnvironmentObject private var session: AppSessionStore
    let item: ATHLTHMarketplaceListing
    @EnvironmentObject private var social: SocialStore
    @State private var accessRevoked = false
    @State private var showingCreator = false
    @State private var messageDraft: MessageShareDraft?
    @State private var showingProfile = false
    @State private var showingVersions = false
    @State private var exerciseVersions: [ExerciseVersionRow] = []
    @State private var versionLoading = false
    @State private var versionRequestID = UUID()
    @State private var moreVersions = false
    @State private var selectedRevision: Int?
    @State private var versionError: String?
    @State private var showingReport = false
    @State private var reported = false
    @State private var favorited = false
    @State private var favoriteBusy = false
    @State private var exercise: ATHLTHMarketplaceExercise?
    @State private var plan: TrainingPlan?
    @State private var workout: PlannedSession?
    @State private var unavailable = false
    @State private var saved = false
    @State private var saving = false
    @State private var importingCopy = false
    @State private var publicationRevision: Int?
    @State private var downloadedRevision: Int?
    @State private var showingRating = false
    @State private var rating = 0
    @State private var interactionError: String?
    @State private var loadedOwner: UUID?

    var body: some View {
        Group {
            if accessRevoked || social.isMarketplaceCreatorBlocked(item.ownerID) {
                ContentUnavailableView(tr("Content unavailable", "Innholdet er ikke tilgjengelig"), systemImage: "lock")
            } else if !session.signedIn {
                ContentUnavailableView(tr("Sign in to view", "Logg inn for å se innholdet"), systemImage: "lock")
            } else if item.sourceType == "community_route" {
                RouteLibraryDetailLoader(routeID: item.itemID, sourceType: "community",
                    marketplaceRatingAction: canInteract ? { showingRating = true } : nil,
                    onMarketplaceDownload: canInteract ? { Task { await recordInteraction(download: true) } } : nil,
                    marketplaceAccessCheck: { await verifyRouteAccess() },
                    marketplaceExtraActions: AnyView(extraActions))
                    .id(session.profile.userID)
                    .safeAreaInset(edge: .top, spacing: 0) { creatorLabel }
            } else if loadedOwner != session.profile.userID {
                ProgressView()
            } else if unavailable {
                ContentUnavailableView(tr("Content unavailable", "Innholdet er ikke tilgjengelig"),
                    systemImage: "lock", description: Text(tr("It may have been removed or made private.",
                                                              "Det kan være fjernet eller gjort privat.")))
            } else if let exercise {
                let attachment = ATHLTHSharedExerciseAttachment(name: exercise.exerciseName,
                    sourceID: exercise.id, sourceIdentifier: nil, snapshot: exercise.snapshot,
                    originalCreatorID: exercise.creatorID, originalCreatorUsername: exercise.creatorUsername,
                    originalExerciseID: exercise.id)
                ATHLTHLinkedExerciseDetailView(block: attachment.previewBlock,
                    sharedByUsername: exercise.creatorUsername, originalCreatorID: exercise.creatorID,
                    originalCreatorUsername: exercise.creatorUsername, originalExerciseID: exercise.id,
                    marketplaceRatingAction: canInteract ? { showingRating = true } : nil,
                    marketplaceCanImport: canInteract ? { await verifyExerciseAccess() } : nil,
                    onMarketplaceImport: canInteract ? {
                        let revision = exercise.reviewVersion ?? item.reviewVersion
                        Task { await recordInteraction(download: true, exerciseRevision: revision) }
                    } : nil,
                    marketplaceExtraActions: AnyView(extraActions),
                    marketplaceVersion: exercise.reviewVersion ?? item.reviewVersion)
                    .id(exercise.reviewVersion ?? item.reviewVersion)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        HStack {
                            creatorLabel
                            Text("v\(exercise.reviewVersion ?? item.reviewVersion)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .padding(.trailing, 16)
                        }
                        .background(ATHLTHPlanDesign.canvas)
                    }
            } else if let plan {
                ATHLTHReusablePlanLibraryPreview(plan: plan, onSchedule: nil)
                    .safeAreaInset(edge: .top, spacing: 0) { creatorLabel }
                    .safeAreaInset(edge: .bottom) { saveButton }
            } else if let workout {
                ScrollView {
                    creatorLabel
                    ATHLTHWorkoutRecipePreview(title: workout.title, summary: workout.notes ?? "",
                        category: workout.workoutCategory ?? "custom", symbol: workout.kind.systemImage,
                        difficulty: nil, durationMinutes: workout.durationMinutes,
                        blocks: ATHLTHUnifiedWorkout.editorBlocks(from: workout))
                        .padding(16)
                }
                .safeAreaInset(edge: .bottom) { saveButton }
            } else {
                ProgressView()
            }
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if session.signedIn && !accessRevoked && !social.isMarketplaceCreatorBlocked(item.ownerID) && (item.kind == .plan || item.kind == .workout || item.kind == .recovery) && !unavailable {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if canInteract { Button(tr("Rate", "Gi vurdering"), systemImage: "star") { showingRating = true } }
                        extraActions
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel(tr("Marketplace actions", "Markedsplasshandlinger"))
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .athlthMarketplaceBlockDidChange)) { notification in
            if notification.object as? UUID == item.ownerID {
                accessRevoked = true; exercise = nil; plan = nil; workout = nil; showingRating = false
                showingCreator = false; showingReport = false; showingProfile = false; showingVersions = false; exerciseVersions = []; messageDraft = nil
            }
        }
        .sheet(item: Binding(get: { messageDraft.map { ShareDraftPresentation(draft: $0) } }, set: { if $0 == nil { messageDraft = nil } })) { item in
            ATHLTHDirectShareSheet(draft: item.draft, mutualFollowsOnly: self.item.visibility == "friends")
        }
        .sheet(isPresented: $showingProfile) {
            NavigationStack { FriendProfileView(userID: item.ownerID) }
        }
        .sheet(isPresented: $showingVersions) {
            NavigationStack {
                List {
                    if let versionError { Text(versionError).foregroundStyle(.secondary) }
                    ForEach(exerciseVersions) { row in
                        Button {
                            selectedRevision = row.revision
                        } label: {
                            HStack {
                                Text("v\(row.revision)").font(.headline)
                                if row.revision == exerciseVersions.first?.revision {
                                    Text(tr("Latest", "Nyeste")).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if row.revision == selectedRevision {
                                    ProgressView()
                                } else if row.revision == exercise?.reviewVersion {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        .disabled(selectedRevision != nil || versionLoading)
                    }
                    if versionLoading {
                        ProgressView()
                    } else if moreVersions || (exerciseVersions.isEmpty && versionError != nil) {
                        Button(tr("Show more", "Vis flere")) { Task { await loadVersions(reset: false) } }
                            .disabled(selectedRevision != nil)
                    }
                }
                .navigationTitle(tr("Versions", "Versjoner"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close", "Lukk")) { showingVersions = false } } }
                .task { await loadVersions(reset: true) }
                .task(id: selectedRevision) {
                    if let selectedRevision { await selectVersion(selectedRevision) }
                }
                .onDisappear {
                    versionRequestID = UUID()
                    versionLoading = false
                    selectedRevision = nil
                }
            }
        }
        .sheet(isPresented: $showingCreator) {
            NavigationStack {
                ATHLTHUnifiedMarketplaceView(creatorID: item.ownerID, creatorName: item.creatorUsername)
            }
        }
        .confirmationDialog(tr("Report content", "Rapporter innhold"), isPresented: $showingReport, titleVisibility: .visible) {
            Button(tr("Unsafe training advice", "Farlig treningsinnhold")) { Task { await report("unsafe") } }
            Button(tr("Inappropriate content", "Upassende innhold")) { Task { await report("inappropriate") } }
            Button(tr("Incorrect information", "Feilaktig informasjon")) { Task { await report("incorrect") } }
            Button(tr("Copyright", "Opphavsrett")) { Task { await report("copyright") } }
            Button(tr("Other", "Annet")) { Task { await report("other") } }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        }
        .sheet(isPresented: $showingRating) {
            VStack(spacing: 22) {
                Text(tr("Rate content", "Gi vurdering"))
                    .font(.title2.weight(.semibold))
                Text(item.title).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    ForEach(1...5, id: \.self) { value in
                        Button { rating = value } label: {
                            Image(systemName: value <= rating ? "star.fill" : "star")
                                .font(.title2)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(value)/5")
                        .accessibilityAddTraits(value == rating ? .isSelected : [])
                    }
                }
                Button(tr("Save rating", "Lagre vurdering")) {
                    Task {
                        if await recordInteraction(rating: rating) { showingRating = false }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.accentDeep)
                .disabled(rating == 0 || saving)
            }
            .padding(24)
            .presentationDetents([.medium])
        }
        .alert(tr("Marketplace", "Markedsplass"),
            isPresented: Binding(get: { interactionError != nil }, set: { if !$0 { interactionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(interactionError ?? "") }
        .task(id: session.profile.userID) { saved = false; rating = 0; await load(); await loadOwnRating(); await loadFavorite() }

    }

    private var canInteract: Bool { session.signedIn && !accessRevoked && item.ownerID != session.profile.userID && !social.isMarketplaceCreatorBlocked(item.ownerID) }

    @ViewBuilder
    private var extraActions: some View {
        if item.kind == .exercise {
            Button(tr("Choose version", "Velg versjon"), systemImage: "clock.arrow.circlepath") { showingVersions = true }
        }
        Button(tr("Creator's content", "Se skaperens innhold"), systemImage: "person.crop.circle") {
            showingCreator = true
        }
        if session.signedIn && !accessRevoked {
            Button(tr("Share in messages", "Del i meldinger"), systemImage: "paperplane") {
                do {
                    messageDraft = try MessageShareDraft(kind: .marketplace, title: item.title,
                        snapshot: ATHLTHMarketplaceMessageReference(sourceType: item.sourceType, itemID: item.itemID),
                        sourceObjectID: item.itemID, sourceOwnerID: item.ownerID,
                        requiresMutualFollow: false)
                } catch { interactionError = error.localizedDescription }
            }
        }
        if canInteract {
            Button(favorited ? tr("Remove favorite", "Fjern fra favoritter") : tr("Add to favorites", "Legg til i favoritter"),
                   systemImage: favorited ? "star.fill" : "star") { Task { await toggleFavorite() } }
                .disabled(favoriteBusy)
            Button(tr("Report content", "Rapporter innhold"), systemImage: "flag") { showingReport = true }
                .disabled(reported)
        }
    }

    private struct ShareDraftPresentation: Identifiable {
        let draft: MessageShareDraft
        var id: UUID { draft.sourceObjectID ?? UUID() }
    }
    private struct FavoriteWrite: Codable {
        let user_id: UUID
        let source_type: String
        let item_id: UUID
    }
    @MainActor private func loadFavorite() async {
        favorited = false
        guard canInteract else { return }
        let owner = session.profile.userID
        do {
            let rows: [FavoriteWrite] = try await SupabaseEnvironment.client.from("athlth_marketplace_favorites")
                .select().eq("user_id", value: owner.uuidString)
                .eq("source_type", value: item.sourceType).eq("item_id", value: item.itemID.uuidString)
                .limit(1).execute().value
            guard owner == session.profile.userID, !Task.isCancelled else { return }
            favorited = !rows.isEmpty
        } catch { }
    }
    @MainActor private func toggleFavorite() async {
        guard canInteract, !favoriteBusy else { return }
        favoriteBusy = true
        defer { favoriteBusy = false }
        let owner = session.profile.userID
        do {
            if favorited {
                try await SupabaseEnvironment.client.from("athlth_marketplace_favorites").delete()
                    .eq("user_id", value: owner.uuidString).eq("source_type", value: item.sourceType)
                    .eq("item_id", value: item.itemID.uuidString).execute()
            } else {
                try await SupabaseEnvironment.client.from("athlth_marketplace_favorites")
                    .insert(FavoriteWrite(user_id: owner, source_type: item.sourceType, item_id: item.itemID)).execute()
            }
            guard owner == session.profile.userID else { return }
            favorited.toggle()
            NotificationCenter.default.post(name: .athlthMarketplaceInteractionDidChange, object: owner,
                userInfo: ["listingID": item.id, "favorite": favorited])
        } catch { if owner == session.profile.userID { interactionError = error.localizedDescription } }
    }

    private struct ReportWrite: Encodable {
        let source_type: String
        let item_id: UUID
        let reporter_id: UUID
        let title: String
        let reason: String
    }

    @MainActor
    private func report(_ reason: String) async {
        guard canInteract, !reported else { return }
        let owner = session.profile.userID
        do {
            try await SupabaseEnvironment.client.from("athlth_marketplace_reports")
                .insert(ReportWrite(source_type: item.sourceType, item_id: item.itemID,
                    reporter_id: owner, title: String(item.title.prefix(160)), reason: reason))
                .execute()
            guard owner == session.profile.userID else { return }
            reported = true
            interactionError = tr("Report submitted.", "Rapporten er sendt.")
        } catch {
            if owner == session.profile.userID {
                interactionError = tr("Could not submit report. You may already have reported this item.",
                                      "Kunne ikke sende rapporten. Du kan allerede ha rapportert innholdet.")
            }
        }
    }

    private struct OwnRating: Decodable { let rating: Int?; let downloaded_revision: Int? }

    @MainActor
    private func loadOwnRating() async {
        guard canInteract else { return }
        let owner = session.profile.userID
        do {
            let rows: [OwnRating] = try await SupabaseEnvironment.client
                .from("athlth_marketplace_interactions").select("rating,downloaded_revision")
                .eq("source_type", value: item.sourceType).eq("item_id", value: item.itemID.uuidString)
                .eq("user_id", value: owner.uuidString).limit(1).execute().value
            guard !Task.isCancelled, owner == session.profile.userID else { return }
            rating = rows.first?.rating ?? 0
            downloadedRevision = rows.first?.downloaded_revision
        } catch { /* A new rating may still be submitted. */ }
    }

    private struct ExerciseVersionRow: Decodable, Identifiable {
        let revision: Int
        var id: Int { revision }
    }

    private struct VersionContent: Decodable { let content: ATHLTHMarketplaceExercise }

    @MainActor private func loadVersions(reset: Bool) async {
        let owner = session.profile.userID
        guard !Task.isCancelled, showingVersions, !accessRevoked, session.signedIn,
              reset || (!versionLoading && moreVersions && selectedRevision == nil) else { return }
        let token = UUID()
        versionRequestID = token
        if reset { exerciseVersions = []; moreVersions = false }
        versionError = nil
        versionLoading = true
        defer { if versionRequestID == token { versionLoading = false } }
        do {
            var query = SupabaseEnvironment.client.from("athlth_marketplace_review_versions")
                .select("revision").eq("source_type", value: "exercise")
                .eq("item_id", value: item.itemID.uuidString).eq("status", value: "approved")
            if let last = exerciseVersions.last { query = query.lt("revision", value: last.revision) }
            let rows: [ExerciseVersionRow] = try await query.order("revision", ascending: false)
                .limit(26).execute().value
            guard !Task.isCancelled, versionRequestID == token, session.signedIn, session.profile.userID == owner, !accessRevoked, showingVersions else { return }
            moreVersions = rows.count > 25
            exerciseVersions.append(contentsOf: rows.prefix(25))
        } catch {
            if !Task.isCancelled, versionRequestID == token, showingVersions,
               session.profile.userID == owner, !accessRevoked {
                versionError = tr("Could not load versions.", "Kunne ikke laste versjoner.")
            }
        }
    }

    @MainActor private func selectVersion(_ revision: Int) async {
        let owner = session.profile.userID
        guard !Task.isCancelled, selectedRevision == revision, showingVersions else { return }
        let token = versionRequestID
        versionError = nil
        defer { if versionRequestID == token && selectedRevision == revision { selectedRevision = nil } }
        do {
            let row: VersionContent = try await SupabaseEnvironment.client
                .from("athlth_marketplace_review_versions").select("content")
                .eq("source_type", value: "exercise").eq("item_id", value: item.itemID.uuidString)
                .eq("revision", value: revision).eq("status", value: "approved").single().execute().value
            guard !Task.isCancelled, versionRequestID == token, selectedRevision == revision,
                  session.signedIn, session.profile.userID == owner, !accessRevoked,
                  !social.isMarketplaceCreatorBlocked(item.ownerID), showingVersions else { return }
            guard row.content.id == item.itemID, row.content.reviewVersion == revision else {
                versionError = tr("Version unavailable.", "Versjonen er ikke tilgjengelig.")
                return
            }
            exercise = row.content
            showingVersions = false
        } catch {
            if !Task.isCancelled, versionRequestID == token, showingVersions,
               session.profile.userID == owner, !accessRevoked {
                versionError = tr("Version unavailable.", "Versjonen er ikke tilgjengelig.")
            }
        }
    }

    @MainActor private func verifyRouteAccess() async -> Bool {
        let account = session.profile.userID
        guard session.signedIn, !accessRevoked, !social.isMarketplaceCreatorBlocked(item.ownerID) else { return false }
        do {
            let rows: [ATHLTHMarketplaceListing] = try await SupabaseEnvironment.client
                .rpc("search_athlth_library_marketplace_v6",
                     params: ATHLTHMarketplaceLookup(p_item: item.itemID, p_source: item.sourceType)).execute().value
            guard !Task.isCancelled, session.signedIn, session.profile.userID == account,
                  !accessRevoked, !social.isMarketplaceCreatorBlocked(item.ownerID) else { return false }
            guard let latest = rows.first, latest.id == item.id, latest.ownerID == item.ownerID,
                  latest.reviewVersion == item.reviewVersion else {
                accessRevoked = true
                return false
            }
            return true
        } catch {
            if !Task.isCancelled && session.profile.userID == account {
                interactionError = tr("Could not check route access. Try again.",
                                      "Kunne ikke bekrefte tilgang til ruten. Prøv igjen.")
            }
            return false
        }
    }

    @MainActor
    private func verifyExerciseAccess() async -> Bool {
        let owner = session.profile.userID
        guard canInteract else { return false }
        do {
            guard let selected = exercise else { return false }
            let _: ExerciseVersionRow = try await SupabaseEnvironment.client
                .from("athlth_marketplace_review_versions").select("revision")
                .eq("source_type", value: "exercise").eq("item_id", value: item.itemID.uuidString)
                .eq("revision", value: selected.reviewVersion ?? item.reviewVersion)
                .eq("status", value: "approved").single().execute().value
            return !Task.isCancelled && canInteract && session.profile.userID == owner &&
                selected.id == exercise?.id && selected.reviewVersion == exercise?.reviewVersion
        } catch {
            interactionError = tr("Content is no longer available.", "Innholdet er ikke lenger tilgjengelig.")
            return false
        }
    }

    @discardableResult
    @MainActor
    private func recordInteraction(rating: Int? = nil, download: Bool = false, exerciseRevision: Int? = nil) async -> Bool {
        guard canInteract, !saving else { return false }
        let owner = session.profile.userID
        saving = true
        defer { saving = false }
        do {
            try await SupabaseEnvironment.client.rpc("record_athlth_marketplace_interaction_v2",
                params: ATHLTHMarketplaceInteractionParams(p_source: item.sourceType, p_id: item.itemID,
                    p_rating: rating, p_download: download, p_revision: download ? (exerciseRevision ?? publicationRevision) : nil)).execute()
            guard session.profile.userID == owner else { return false }
            NotificationCenter.default.post(name: .athlthMarketplaceInteractionDidChange, object: owner,
                userInfo: ["listingID": item.id])
            return true
        } catch {
            if session.profile.userID == owner {
                interactionError = tr("Could not register the marketplace action. Try again.",
                                      "Kunne ikke registrere handlingen på markedsplassen. Prøv igjen.")
            }
            return false
        }
    }

    private var saveButton: some View {
        Button {
            // Reload on saving so revoked content cannot be imported from a
            // stale open preview. Imported content is an independent private copy.
            Task {
                guard !importingCopy, !alreadySaved else { return }
                let owner = session.profile.userID
                importingCopy = true
                defer { importingCopy = false }
                await load()
                await loadOwnRating()
                guard !unavailable, session.signedIn, canInteract, !alreadySaved,
                      loadedOwner == owner, session.profile.userID == owner else { return }
                if let plan { session.saveSharedPlan(plan, sourceOwnerID: item.ownerID, sourcePlanID: plan.id) }
                else if let workout {
                    session.saveSharedWorkout(workout, sourceOwnerID: item.ownerID, sourceSessionID: workout.id)
                } else { return }
                saved = true
                if let publicationRevision {
                    AccountLocalStorage.write(publicationRevision, name: importRevisionKey, userID: owner)
                }
                await recordInteraction(download: true)
            }
        } label: {
            Label(alreadySaved ? tr("Saved", "Lagret") : (updateAvailable ? tr("Save new version as a copy", "Lagre ny versjon som kopi") : (item.kind == .plan
                    ? tr("Add to My Plans", "Legg til i Mine planer")
                    : tr("Add to My Workouts", "Legg til i Mine økter"))),
                  systemImage: alreadySaved ? "checkmark" : "square.and.arrow.down")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(ATHLTHTheme.accentDeep)
        .disabled(alreadySaved || saving || importingCopy || !canInteract)
        .padding(14)
        .background(ATHLTHPlanDesign.canvas)
    }

    private var importRevisionKey: String { "marketplace-import-revision-" + item.itemID.uuidString }

    private var updateAvailable: Bool {
        guard item.sourceType == "publication", let publicationRevision else { return false }
        let localRevision = AccountLocalStorage.read(Int.self, name: importRevisionKey, userID: session.profile.userID)
        guard let imported = [localRevision, downloadedRevision].compactMap({ $0 }).max() else { return false }
        return imported < publicationRevision
    }

    private var alreadySaved: Bool {
        if saved { return true }
        if updateAvailable { return false }
        if let plan {
            return session.planTemplates.contains {
                $0.sharedSourceOwnerID == item.ownerID && $0.sharedSourcePlanID == plan.id
            }
        }
        if let workout {
            return session.savedWorkoutTemplates.contains {
                $0.sharedSourceOwnerID == item.ownerID && $0.sharedSourceSessionID == workout.id
            }
        }
        return false
    }

    @ViewBuilder
    private var creatorLabel: some View {
        if !item.creatorUsername.isEmpty {
            Button(tr("Created by @", "Laget av @") + item.creatorUsername) { showingProfile = true }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .padding(.horizontal, 16)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHPlanDesign.canvas)
        }
    }

    @MainActor
    private func load() async {
        let owner = session.profile.userID
        loadedOwner = nil
        exercise = nil; plan = nil; workout = nil; unavailable = false; publicationRevision = nil
        guard session.signedIn, item.sourceType != "community_route" else { return }
        do {
            switch item.sourceType {
            case "exercise":
                let value: ATHLTHMarketplaceExercise = try await SupabaseEnvironment.client
                    .from("exercise_marketplace").select().eq("id", value: item.itemID.uuidString)
                    .single().execute().value
                guard !Task.isCancelled, session.profile.userID == owner else { return }
                exercise = value
                ATHLTHMarketplaceExerciseSeen.mark(item.itemID, revision: value.reviewVersion ?? item.reviewVersion, userID: owner)
            case "social_plan":
                let value: ATHLTHMarketplaceSocialPlan = try await SupabaseEnvironment.client
                    .from("social_training_plans").select("plan").eq("id", value: item.itemID.uuidString)
                    .single().execute().value
                guard !Task.isCancelled, session.profile.userID == owner else { return }
                plan = value.plan
            case "publication":
                let value: ATHLTHMarketplacePayload = try await SupabaseEnvironment.client
                    .from("athlth_library_publications").select("payload,revision")
                    .eq("id", value: item.itemID.uuidString).single().execute().value
                guard !Task.isCancelled, session.profile.userID == owner else { return }
                publicationRevision = value.revision
                let data = Data(value.payload.utf8)
                if item.kind == .plan { plan = try JSONDecoder().decode(TrainingPlan.self, from: data) }
                else { workout = try JSONDecoder().decode(PlannedSession.self, from: data) }
            default: unavailable = true
            }
        } catch {
            guard !Task.isCancelled, session.profile.userID == owner else { return }
            unavailable = true
        }
        guard !Task.isCancelled, session.profile.userID == owner else { return }
        loadedOwner = owner
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

private struct ATHLTHMarketplaceOwnPublication: Decodable, Identifiable {
    let id: UUID
    let sourceID: UUID
    let kind: ATHLTHMarketplaceKind
    let title: String
    let visibility: String
    let sourceType: String
    let revision: Int
    let status: String
    enum CodingKeys: String, CodingKey {
        case id, kind, title, visibility, revision, status
        case sourceType = "source_type"
        case sourceID = "source_id"
    }
}
private struct ATHLTHMarketplacePublicationWrite: Encodable {
    let owner_id: UUID
    let source_id: UUID
    let kind: String
    let title: String
    let summary: String
    let visibility: String
    let payload: String
    let activity_category: String?
    let goal: String?
    let level: String?
    let duration_value: Int?
}

/// Publishing is an explicit opt-in. Never scan or publish private account
/// backups, completed sessions, imported copies or received messages.
private struct ATHLTHMarketplacePublishView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var library: ExerciseLibraryStore
    @State private var publications: [ATHLTHMarketplaceOwnPublication] = []
    @State private var busy = false
    @State private var error: String?
    @State private var loadedOwner: UUID?
    @State private var pending: PendingPublication?
    @State private var publicationGoal: ATHLTHMarketplaceGoal?
    @State private var publicationLevel: ATHLTHMarketplaceLevel?
    @State private var publicationScope = "public"
    @State private var previewConfirmed = false

    private struct PendingPublication: Identifiable {
        let id = UUID()
        let title: String
        let preview: AnyView
        let action: @MainActor (String, ATHLTHMarketplaceGoal?, ATHLTHMarketplaceLevel?) async throws -> Void
    }

    private var exercises: [ExerciseLibraryEntry] {
        library.customExercises.filter { ATHLTHPersonalExerciseSharing.isEligible($0, ownerID: session.profile.userID) }
    }
    private var routes: [TrainingRoute] {
        ATHLTHPersonalSharePolicy.savedRoutes(session.savedRoutes, ownerID: session.profile.userID)
    }
    private var plans: [TrainingPlan] {
        ATHLTHPersonalSharePolicy.savedPlans(session.planTemplates + session.trainingPlans,
                                            ownerID: session.profile.userID)
    }
    private var workouts: [PlannedSession] {
        ATHLTHPersonalSharePolicy.savedWorkouts(session.personalWorkoutTemplates)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(tr("Choose what you want to share. Friends means mutual follows. Publications remain available until you withdraw them.",
                        "Velg selv hva du vil dele. Venner betyr gjensidig følge. Publiseringer er tilgjengelige til du trekker dem tilbake."))
                    .font(.subheadline).foregroundStyle(.secondary)
                if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
                if loadedOwner != session.profile.userID {
                    ProgressView().frame(maxWidth: .infinity)
                    if !busy { Button(tr("Try again", "Prøv igjen")) { Task { await refresh() } } }
                } else {
                    NavigationLink {
                        ATHLTHUnifiedMarketplaceView(creatorID: session.profile.userID, creatorName: session.profile.username)
                    } label: {
                        Label(tr("My published content & statistics", "Mine publiseringer og statistikk"), systemImage: "chart.bar.xaxis")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(tr("My publications", "Mine publiseringer")).font(.headline)
                    ForEach(publications) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.subheadline.weight(.semibold))
                                Text(item.kind.title + " · " + scopeTitle(item.visibility) + " · v\(item.revision)")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(reviewTitle(item.status)).font(.caption.weight(.medium))
                                    .foregroundStyle(item.status == "approved" ? ATHLTHPlanDesign.accentInk : .secondary)
                            }
                            Spacer()
                            Button(tr("Withdraw", "Trekk tilbake"), role: .destructive) {
                                Task { await withdraw(item) }
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .padding(12)
                        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                    if publications.isEmpty {
                        Text(tr("No publications yet.", "Ingen publiseringer ennå."))
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    Text(tr("Your training plans", "Dine treningsplaner")).font(.headline)
                    ForEach(plans) { plan in
                        publicationRow(title: plan.title, kind: .plan,
                            preview: AnyView(ATHLTHReusablePlanLibraryPreview(plan: safePlanPreview(plan), onSchedule: nil))) { visibility, goal, level in
                            let draft = try ATHLTHShareDraftFactory.plan(plan, library: library.allExercises,
                                ownerID: session.profile.userID, savedPlans: plans)
                            try await publish(draft, kind: .plan, visibility: visibility, goal: goal, level: level, durationValue: plan.weeks.count)
                        }
                    }
                    Text(tr("Your workouts & recovery", "Dine økter og restitusjon")).font(.headline)
                    ForEach(workouts) { workout in
                        publicationRow(title: workout.title, kind: ATHLTHMarketplaceKind.workoutKind(workout),
                            preview: AnyView(ScrollView {
                                let safe = ATHLTHShareDraftFactory.safeWorkout(workout, library: library.allExercises)
                                ATHLTHWorkoutRecipePreview(title: safe.title, summary: safe.notes ?? "",
                                    category: safe.workoutCategory ?? "custom", symbol: safe.kind.systemImage,
                                    difficulty: nil, durationMinutes: safe.durationMinutes,
                                    blocks: ATHLTHUnifiedWorkout.editorBlocks(from: safe)).padding(16)
                            })) { visibility, goal, level in
                            let draft = try ATHLTHShareDraftFactory.workout(workout, library: library.allExercises,
                                ownerID: session.profile.userID, savedWorkouts: workouts)
                            try await publish(draft, kind: ATHLTHMarketplaceKind.workoutKind(workout), visibility: visibility,
                                activity: ATHLTHPlannedWorkoutType.from(workout).rawValue, goal: goal, level: level, durationValue: workout.durationMinutes)
                        }
                    }
                    Text(tr("Your exercises", "Dine øvelser")).font(.headline)
                    ForEach(exercises) { entry in
                        NavigationLink {
                            ExerciseDetailView(entry: entry, selectionTitle: nil, onSelect: nil)
                        } label: {
                            Label(entry.canonicalName, systemImage: "dumbbell")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(tr("Your routes", "Dine ruter")).font(.headline)
                    ForEach(routes) { route in
                        NavigationLink {
                            RouteDetailView(route: route)
                        } label: {
                            Label(route.title, systemImage: "map")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(tr("New or edited publications are hidden from other athletes until approved.",
                            "Nye og endrede publiseringer er skjult for andre utøvere til de er godkjent."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .disabled(busy || !session.signedIn)
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(tr("My publications", "Mine publiseringer"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(tr("Done", "Ferdig")) { dismiss() }
            }
        }
        .task(id: session.profile.userID) { await refresh() }
        .sheet(item: $pending) { item in
            NavigationStack {
                Form {
                    Section(item.title) {
                        Picker(tr("Visibility", "Synlighet"), selection: $publicationScope) {
                            Text(scopeTitle("public")).tag("public")
                            Text(scopeTitle("friends")).tag("friends")
                        }
                        Picker(tr("Goal", "Mål"), selection: $publicationGoal) {
                            Text(tr("Not specified", "Ikke angitt")).tag(Optional<ATHLTHMarketplaceGoal>.none)
                            ForEach(ATHLTHMarketplaceGoal.allCases) { Text($0.title).tag(Optional($0)) }
                        }
                        Picker(tr("Level", "Nivå"), selection: $publicationLevel) {
                            Text(tr("Not specified", "Ikke angitt")).tag(Optional<ATHLTHMarketplaceLevel>.none)
                            ForEach(ATHLTHMarketplaceLevel.allCases) { Text($0.title).tag(Optional($0)) }
                        }
                    }
                    Section {
                        NavigationLink {
                            item.preview
                                .navigationTitle(tr("Preview", "Forhåndsvisning"))
                                .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            Label(tr("Preview publication", "Forhåndsvis publiseringen"), systemImage: "eye")
                        }
                        Toggle(tr("I have reviewed the preview", "Jeg har gjennomgått forhåndsvisningen"), isOn: $previewConfirmed)
                    }
                    Button(tr("Submit for review", "Send til kontroll")) {
                        let scope = publicationScope; let goal = publicationGoal; let level = publicationLevel
                        pending = nil
                        run { try await item.action(scope, goal, level) }
                    }
                    .disabled(!previewConfirmed)
                }
                .navigationTitle(tr("Publish content", "Publiser innhold"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "Avbryt")) { pending = nil } } }
            }
        }
    }

    private func publicationRow(title: String, kind: ATHLTHMarketplaceKind, preview: AnyView,
                                action: @escaping @MainActor (String, ATHLTHMarketplaceGoal?, ATHLTHMarketplaceLevel?) async throws -> Void) -> some View {
        HStack {
            Label(title, systemImage: kind.symbol).font(.subheadline.weight(.medium))
            Spacer()
            Button {
                publicationGoal = nil; publicationLevel = nil; publicationScope = "public"; previewConfirmed = false
                pending = PendingPublication(title: title, preview: preview, action: action)
            } label: {
                Text(tr("Publish", "Publiser")).font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 12)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    @MainActor
    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        let owner = session.profile.userID
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                guard session.signedIn, session.profile.userID == owner else { return }
                try await action()
                guard session.profile.userID == owner else { return }
                await refresh()
            } catch {
                if session.profile.userID == owner { self.error = error.localizedDescription }
            }
        }
    }

    @MainActor
    private func publish(_ draft: MessageShareDraft, kind: ATHLTHMarketplaceKind, visibility: String, activity: String? = nil, goal: ATHLTHMarketplaceGoal? = nil, level: ATHLTHMarketplaceLevel? = nil, durationValue: Int? = nil) async throws {
        let owner = session.profile.userID
        guard let sourceID = draft.sourceObjectID, draft.sourceOwnerID == owner, session.signedIn else { return }
        let row = ATHLTHMarketplacePublicationWrite(owner_id: owner, source_id: sourceID,
            kind: kind.rawValue, title: String(draft.title.prefix(160)),
            summary: String((draft.subtitle ?? "").prefix(1000)), visibility: visibility, payload: draft.payload, activity_category: activity,
            goal: goal?.rawValue, level: level?.rawValue, duration_value: durationValue.flatMap { $0 > 0 ? $0 : nil })
        try await SupabaseEnvironment.client.from("athlth_library_publications")
            .upsert(row, onConflict: "owner_id,source_id").execute()
    }

    @MainActor
    private func withdraw(_ item: ATHLTHMarketplaceOwnPublication) async {
        let owner = session.profile.userID
        guard !busy, loadedOwner == owner else { return }
        busy = true
        defer { busy = false }
        do {
            switch item.sourceType {
            case "exercise":
                try await SupabaseEnvironment.client.from("exercise_marketplace").delete()
                    .eq("id", value: item.id.uuidString).eq("creator_id", value: owner.uuidString).execute()
                if var exercise = library.customExercises.first(where: { $0.id == item.id })?.exercise {
                    exercise.visibility = .privateOnly
                    exercise.isVisibleOutsideOwnerLibrary = false
                    library.updateCustomExercise(exercise)
                }
            case "community_route":
                try await SupabaseEnvironment.client.from("community_routes").update(["visibility": "private"])
                    .eq("id", value: item.id.uuidString).eq("owner_id", value: owner.uuidString).execute()
                session.updateSavedRoute(item.id, visibility: .privateOnly)
            case "social_plan":
                try await SupabaseEnvironment.client.from("social_training_plans").update(["visibility": "private"])
                    .eq("id", value: item.id.uuidString).eq("owner_id", value: owner.uuidString).execute()
                if let plan = plans.first(where: { $0.id == item.id }) {
                    _ = session.updateTrainingPlanMetadata(planID: plan.id, title: plan.title, summary: plan.summary,
                        visibility: .privateOnly, tags: plan.tags, startDate: plan.startDate ?? Date())
                }
            default:
                try await SupabaseEnvironment.client.from("athlth_library_publications")
                    .delete().eq("id", value: item.id.uuidString).eq("owner_id", value: owner.uuidString).execute()
            }
            guard owner == session.profile.userID else { return }
            await refresh()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    private func refresh() async {
        let owner = session.profile.userID
        loadedOwner = nil
        publications = []
        guard session.signedIn else { return }
        do {
            let rows: [ATHLTHMarketplaceOwnPublication] = try await SupabaseEnvironment.client
                .rpc("athlth_my_marketplace_publications").execute().value
            guard !Task.isCancelled, session.profile.userID == owner else { return }
            publications = rows
            loadedOwner = owner
        } catch {
            if !Task.isCancelled, session.profile.userID == owner { self.error = error.localizedDescription }
        }
    }

    private func safePlanPreview(_ plan: TrainingPlan) -> TrainingPlan {
        guard let draft = try? ATHLTHShareDraftFactory.plan(plan, library: library.allExercises,
            ownerID: session.profile.userID, savedPlans: plans),
              let copy = try? JSONDecoder().decode(TrainingPlan.self, from: Data(draft.payload.utf8)) else { return plan }
        return copy
    }
    private func reviewTitle(_ status: String) -> String {
        switch status {
        case "approved": return tr("Approved", "Godkjent")
        case "rejected": return tr("Rejected", "Avvist")
        case "hidden": return tr("Hidden", "Skjult")
        default: return tr("Pending review", "Til kontroll")
        }
    }
    private func scopeTitle(_ visibility: String) -> String {
        visibility == "friends" ? tr("Friends", "Venner") : tr("Public", "Offentlig")
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

/// Small, memory-pressure-aware cache for the bundled hub artworks.
@MainActor
private final class LibraryHubArtworkCache {
    static let shared = LibraryHubArtworkCache()
    private let images = NSCache<NSString, UIImage>()

    private init() {
        images.countLimit = 8
        images.totalCostLimit = 16 * 1024 * 1024
    }

    func image(named name: String) -> UIImage? {
        let key = name as NSString
        if let existing = images.object(forKey: key) { return existing }
        guard let source = UIImage(named: name) else { return nil }
        let width = min(source.size.width * source.scale, 1200)
        let height = width * source.size.height / max(1, source.size.width)
        let thumbnail = source.preparingThumbnail(of: CGSize(width: width, height: height)) ?? source
        let cost = Int(thumbnail.size.width * thumbnail.scale * thumbnail.size.height * thumbnail.scale * 4)
        images.setObject(thumbnail, forKey: key, cost: cost)
        return thumbnail
    }
}

private struct LibraryHubArtwork: View {
    let name: String
    let height: CGFloat

    var body: some View {
        let image = LibraryHubArtworkCache.shared.image(named: name)
        return GeometryReader { geometry in
            (image.map { Image(uiImage: $0) } ?? Image(name))
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private struct LibraryHubCategoryTile: View {
    let title: String
    let detail: String
    let artwork: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            LibraryHubArtwork(name: artwork, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 15))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityHidden(true)
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Library-only compact entry; the shared wellness destination is unchanged.
struct ATHLTHLibraryRecoveryShortcut: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "leaf.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 34, height: 34)
                    .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Recovery and wellness", norwegian: "Restitusjon og velvære"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(ATHLTHLocalization.choose(english: "Breathing, stretching and active recovery", norwegian: "Pust, tøying og aktiv restitusjon"))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .fill(LinearGradient(
                        colors: [ATHLTHAdvancedWorkoutPalette.paper, ATHLTHAdvancedWorkoutPalette.groupSurface],
                        startPoint: .leading, endPoint: .trailing
                    ))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(ATHLTHTheme.planGoldRule, lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-library-recovery-shortcut")
    }
}

struct LibraryHubCollectionRow: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    let count: Int?
    var grid: Bool = false

    private let titleColor = Color(red: 0.17, green: 0.17, blue: 0.18)
    private let detailColor = Color(red: 0.47, green: 0.46, blue: 0.45)

    var body: some View {
        Group {
            if grid {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .center, spacing: 6) {
                        symbolIcon
                        Spacer(minLength: 4)
                        if let count, count > 0 {
                            Text("\(count)")
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(titleColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(alignment: .bottom, spacing: 5) {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(detailColor)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.gray.opacity(0.68))
                            .accessibilityHidden(true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 158,
                       alignment: .topLeading)
                .background(Color.white.opacity(0.96),
                            in: RoundedRectangle(cornerRadius: 18))
            } else {
                HStack(spacing: 12) {
                    symbolIcon
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(titleColor)
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(detailColor)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 2)
                    if let count, count > 0 {
                        Text("\(count)")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.gray.opacity(0.68))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 67)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: grid ? 18 : 12))
        .accessibilityElement(children: .combine)
    }

    private var symbolIcon: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 38, height: 38)
            .background(tint.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

struct LibraryPremiumIntro<Accessory: View>: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    let icon: String
    let accent: Color
    private let accessory: Accessory

    init(
        eyebrow: String,
        title: String,
        subtitle: String,
        icon: String,
        accent: Color,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.eyebrow = eyebrow
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.accent = accent
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 48, height: 48)
                    .background(
                        accent.opacity(0.10),
                        in: RoundedRectangle(
                            cornerRadius: 16,
                            style: .continuous
                        )
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(eyebrow)
                        .font(.caption2.weight(.bold))
                        .tracking(2.6)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )

                    Text(title)
                        .font(
                            .system(
                                size: 30,
                                weight: .semibold,
                                design: .serif
                            )
                        )
                        .foregroundStyle(
                            ATHLTHTheme.primaryText
                        )
                        .fixedSize(
                            horizontal: false,
                            vertical: true
                        )
                }

                Spacer(minLength: 0)
            }

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(
                    horizontal: false,
                    vertical: true
                )

            accessory
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [
                    Color.white.opacity(0.96),
                    accent.opacity(0.055)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 28,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 28,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.94),
                lineWidth: 1
            )
        }
        .shadow(
            color: ATHLTHTheme.accentDeep.opacity(0.035),
            radius: 18,
            y: 8
        )
    }
}

struct LibraryStatPill: View {
    let value: String
    let label: String
    let icon: String
    let tint: Color

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.caption2.weight(.bold))
                .foregroundStyle(tint)

            Text(value)
                .font(.caption.weight(.bold))
                .foregroundStyle(ATHLTHTheme.primaryText)

            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(ATHLTHTheme.mutedText)
        }
        .padding(.horizontal, 10)
        .frame(height: 31)
        .background(
            Color.white.opacity(0.72),
            in: Capsule()
        )
        .overlay {
            Capsule()
                .stroke(
                    Color.black.opacity(0.035),
                    lineWidth: 0.7
                )
        }
    }
}

enum LibraryFavoriteKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case plan
    case workout
    case exercise
    case route

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plan:
            return ATHLTHLocalization.choose(english: "Plans", norwegian: "Planer")
        case .workout:
            return ATHLTHLocalization.choose(english: "Workouts", norwegian: "Økter")
        case .exercise:
            return ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser")
        case .route:
            return ATHLTHLocalization.choose(english: "Routes", norwegian: "Ruter")
        }
    }

    var systemImage: String {
        switch self {
        case .plan: return "calendar.badge.clock"
        case .workout: return "figure.run"
        case .exercise: return "dumbbell.fill"
        case .route: return "map.fill"
        }
    }
}

struct LibraryRecentRecord: Codable, Hashable, Identifiable {
    let itemType: LibraryFavoriteKind
    let itemID: String
    let title: String
    let subtitle: String?
    let icon: String?
    let lastOpenedAt: Date

    var id: String {
        "\(itemType.rawValue)|\(itemID)"
    }
}

@MainActor
final class LibraryRecentsStore: ObservableObject {
    @Published private(set) var items: [LibraryRecentRecord] = []

    private let client: SupabaseClient
    private var activeUserID: UUID?

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    func refresh() {
        guard let user = client.auth.currentUser else {
            activeUserID = nil
            items = []
            return
        }

        guard activeUserID != user.id else { return }
        activeUserID = user.id
        items =
            AccountLocalStorage.read(
                [LibraryRecentRecord].self,
                name: "libraryRecents",
                userID: user.id
            ) ?? []
    }

    func markUsed(
        _ kind: LibraryFavoriteKind,
        itemID: String,
        title: String,
        subtitle: String? = nil,
        icon: String? = nil
    ) {
        guard let user = client.auth.currentUser else { return }

        if activeUserID != user.id {
            activeUserID = user.id
            items =
                AccountLocalStorage.read(
                    [LibraryRecentRecord].self,
                    name: "libraryRecents",
                    userID: user.id
                ) ?? []
        }

        let record = LibraryRecentRecord(
            itemType: kind,
            itemID: itemID,
            title: title,
            subtitle: subtitle,
            icon: icon,
            lastOpenedAt: Date()
        )

        items.removeAll { $0.id == record.id }
        items.insert(record, at: 0)

        if items.count > 20 {
            items = Array(items.prefix(20))
        }

        AccountLocalStorage.write(
            items,
            name: "libraryRecents",
            userID: user.id
        )
    }
}

struct LibraryFavoriteRecord: Codable, Hashable, Identifiable {
    let userID: UUID
    let itemType: LibraryFavoriteKind
    let itemID: String
    let title: String
    let subtitle: String?
    let icon: String?
    let createdAt: Date

    var id: String {
        "\(itemType.rawValue)|\(itemID)"
    }

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case itemType = "item_type"
        case itemID = "item_id"
        case title
        case subtitle
        case icon
        case createdAt = "created_at"
    }
}

@MainActor
final class LibraryFavoritesStore: ObservableObject {
    // Keep remote IDs and pending mutations intact. Expose a canonical,
    // deduplicated favorite list without deleting server rows during upgrade.
    private var storedFavorites: [LibraryFavoriteRecord] = [] {
        didSet {
            guard oldValue != storedFavorites else { return }
            let projected = Self.canonicalFavorites(storedFavorites)
            favoriteKeys = Set(projected.map(\.id))
            favoriteCounts = Dictionary(grouping: projected, by: { $0.itemType }).mapValues(\.count)
            if favorites != projected { favorites = projected }
        }
    }
    private var favoriteKeys: Set<String> = []
    private var favoriteCounts: [LibraryFavoriteKind: Int] = [:]
    @Published private(set) var favorites: [LibraryFavoriteRecord] = []

    /// Coach reads the same canonical, account-scoped favorites as the library.
    /// Do not refresh or create another store just to rank an exercise.
    func coachExerciseIDs(for userID: UUID) -> Set<UUID> {
        guard activeUserID == userID else { return [] }
        return ATHLTHUniversalCoachPolicy.favoriteExerciseIDs(
            favorites.filter { $0.userID == userID && $0.itemType == .exercise }.map(\.itemID))
    }

    private static func canonicalItemID(_ kind: LibraryFavoriteKind, _ itemID: String) -> String {
        guard kind == .exercise, let id = UUID(uuidString: itemID) else { return itemID }
        return ATHLTHExerciseReferenceResolver.canonicalReviewedID(id).uuidString
    }

    static func canonicalFavorites(_ rows: [LibraryFavoriteRecord]) -> [LibraryFavoriteRecord] {
        var seen = Set<String>()
        // Prefer existing canonical metadata when both records are saved.
        return rows.sorted { lhs, rhs in
            let left = Self.canonicalItemID(lhs.itemType, lhs.itemID) == lhs.itemID
            let right = Self.canonicalItemID(rhs.itemType, rhs.itemID) == rhs.itemID
            if left != right { return left }
            return lhs.createdAt > rhs.createdAt
        }.compactMap { row in
            let itemID = Self.canonicalItemID(row.itemType, row.itemID)
            let canonical = LibraryFavoriteRecord(
                userID: row.userID, itemType: row.itemType, itemID: itemID,
                title: row.title, subtitle: row.subtitle, icon: row.icon, createdAt: row.createdAt
            )
            return seen.insert(canonical.id).inserted ? canonical : nil
        }.sorted { $0.createdAt > $1.createdAt }
    }
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var pendingSyncCount = 0

    private let client: SupabaseClient
    private var activeUserID: UUID?
    private var lastRefreshAt: Date?
    private var localMutationRevision = 0
    private var refreshRequestID: UUID?

    private struct PendingFavoriteChange: Codable {
        let revision: UUID
        let kind: LibraryFavoriteKind
        let itemID: String
        let record: LibraryFavoriteRecord?
    }

    private var pendingChanges: [String: PendingFavoriteChange] = [:]

    private func loadPendingChanges(for userID: UUID) {
        pendingChanges = AccountLocalStorage.read(
            [String: PendingFavoriteChange].self,
            name: "libraryFavoritePendingChanges",
            userID: userID
        ) ?? [:]
        pendingSyncCount = pendingChanges.count
        // Reapply durable offline edits immediately after app relaunch or
        // account switch, before any remote refresh can complete.
        storedFavorites = mergePendingChanges(into: storedFavorites)
    }

    private func mergePendingChanges(
        into serverRows: [LibraryFavoriteRecord]
    ) -> [LibraryFavoriteRecord] {
        let pending = Array(pendingChanges.values)
        let pendingIDs = Set(pending.map { "\($0.kind.rawValue)|\($0.itemID)" })
        return serverRows.filter {
            !pendingIDs.contains("\($0.itemType.rawValue)|\($0.itemID)")
        } + pending.compactMap(\.record)
    }

    private func persistPendingChanges(for userID: UUID) {
        pendingSyncCount = pendingChanges.count
        AccountLocalStorage.write(
            pendingChanges,
            name: "libraryFavoritePendingChanges",
            userID: userID
        )
    }

    private func sendChange(_ change: PendingFavoriteChange, userID: UUID) async throws {
        if let record = change.record {
            try await client.from("library_favorites")
                .upsert(record).execute()
        } else {
            try await client.from("library_favorites")
                .delete()
                .eq("user_id", value: userID)
                .eq("item_type", value: change.kind.rawValue)
                .eq("item_id", value: change.itemID)
                .execute()
        }
    }

    private func acknowledgeChange(
        _ change: PendingFavoriteChange, key: String, userID: UUID
    ) {
        guard activeUserID == userID,
              pendingChanges[key]?.revision == change.revision else { return }
        pendingChanges.removeValue(forKey: key)
        persistPendingChanges(for: userID)
    }

    private func retryPendingChanges(for userID: UUID) async {
        for (key, change) in pendingChanges {
            guard activeUserID == userID,
                  client.auth.currentUser?.id == userID else { return }
            // Chain retries into the same per-item queue as user taps.
            // A newer tap must wait for an older retry, not race it.
            let previous = pendingFavoriteWrites[key]
            let retry = Task {
                await previous?.value
                guard activeUserID == userID,
                      client.auth.currentUser?.id == userID,
                      pendingChanges[key]?.revision == change.revision else { return }
                do {
                    try await sendChange(change, userID: userID)
                    acknowledgeChange(change, key: key, userID: userID)
                } catch {
                    guard activeUserID == userID,
                          client.auth.currentUser?.id == userID else { return }
                    errorMessage = error.localizedDescription
                }
            }
            pendingFavoriteWrites[key] = retry
            await retry.value
        }
    }

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    func cachedExerciseIDs(for ownerID: UUID) -> [UUID] {
        guard client.auth.currentUser?.id == ownerID else { return [] }
        let rows = activeUserID == ownerID ? favorites :
            Self.canonicalFavorites(AccountLocalStorage.read(
                [LibraryFavoriteRecord].self, name: "libraryFavorites", userID: ownerID
            ) ?? [])
        return rows.compactMap { row in
            guard row.userID == ownerID, row.itemType == .exercise else { return nil }
            return UUID(uuidString: row.itemID)
        }
    }

    func refresh(force: Bool = false) async {
        guard let user = client.auth.currentUser else {
            activeUserID = nil
            storedFavorites = []
            pendingChanges = [:]
            pendingSyncCount = 0
            refreshRequestID = nil
            isLoading = false
            lastRefreshAt = nil
            errorMessage = nil
            return
        }

        if activeUserID != user.id {
            activeUserID = user.id
            storedFavorites =
                AccountLocalStorage.read(
                    [LibraryFavoriteRecord].self,
                    name: "libraryFavorites",
                    userID: user.id
                ) ?? []
            lastRefreshAt = nil
            refreshRequestID = nil
            isLoading = false
            errorMessage = nil
            loadPendingChanges(for: user.id)
        }

        guard ATHLTHNetworkAvailability.permitsNetworkAttempt else { return }

        // Pending offline mutations must be retried on every library
        // refresh, even within the normal two-minute cache window.
        if !force,
           pendingChanges.isEmpty,
           let lastRefreshAt,
           Date().timeIntervalSince(lastRefreshAt) < 120 {
            return
        }

        guard !isLoading else { return }
        let requestedRevision = localMutationRevision
        let requestID = UUID()
        refreshRequestID = requestID
        isLoading = true
        defer {
            if refreshRequestID == requestID {
                refreshRequestID = nil
                isLoading = false
            }
        }

        do {
            await retryPendingChanges(for: user.id)
            let rows: [LibraryFavoriteRecord] =
                try await client
                    .from("library_favorites")
                    .select()
                    .eq("user_id", value: user.id)
                    .order("created_at", ascending: false)
                    .execute()
                    .value

            // A slow response from account A must never replace account B's
            // storedFavorites after sign-out or a rapid account switch.
            guard activeUserID == user.id,
                  refreshRequestID == requestID,
                  client.auth.currentUser?.id == user.id else { return }
            // Do not replace a favorite the user toggled while the
            // network request was still in flight.
            guard requestedRevision == localMutationRevision else { return }
            // Preserve locally requested changes if the server is still
            // unavailable; retry them at the next refresh.
            storedFavorites = mergePendingChanges(into: rows)
            lastRefreshAt = pendingChanges.isEmpty ? Date() : nil
            persistLocal()
            if pendingChanges.isEmpty { errorMessage = nil }
        } catch {
            guard activeUserID == user.id,
                  refreshRequestID == requestID,
                  client.auth.currentUser?.id == user.id else { return }
            // Favorites remain fully usable from the account-local cache.
            // The next refresh retries Supabase automatically.
            errorMessage = error.localizedDescription
        }
    }

     func isFavorite(
        _ kind: LibraryFavoriteKind,
        itemID: String
    ) -> Bool {
        let canonical = Self.canonicalItemID(kind, itemID)
        return favoriteKeys.contains("\(kind.rawValue)|\(canonical)")
    }

    func count(for kind: LibraryFavoriteKind) -> Int {
        favoriteCounts[kind] ?? 0
    }

    // Serialize writes per favorite. Otherwise rapid star/unstar actions can
    // finish out of order on the server and resurrect a removed favorite.
    private var pendingFavoriteWrites: [String: Task<Void, Never>] = [:]

    func toggle(
        _ kind: LibraryFavoriteKind,
        itemID: String,
        title: String,
        subtitle: String? = nil,
        icon: String? = nil
    ) {
        guard let user = client.auth.currentUser else { return }

        if activeUserID != user.id {
            activeUserID = user.id
            storedFavorites =
                AccountLocalStorage.read(
                    [LibraryFavoriteRecord].self,
                    name: "libraryFavorites",
                    userID: user.id
                ) ?? []
            lastRefreshAt = nil
            refreshRequestID = nil
            isLoading = false
            errorMessage = nil
            loadPendingChanges(for: user.id)
        }

        let canonical = Self.canonicalItemID(kind, itemID)
        let aliases = storedFavorites.filter {
            $0.itemType == kind && Self.canonicalItemID(kind, $0.itemID) == canonical
        }
        if aliases.isEmpty {
            setFavorite(kind, itemID: canonical, title: title, subtitle: subtitle, icon: icon, userID: user.id, remove: false)
        } else {
            // Remove every actual saved alias, including a possible duplicate,
            // using the existing per-item durable offline write queue.
            for id in Set(aliases.map(\.itemID)) {
                setFavorite(kind, itemID: id, title: title, subtitle: subtitle, icon: icon, userID: user.id, remove: true)
            }
        }
    }

    private func setFavorite(
        _ kind: LibraryFavoriteKind, itemID: String, title: String,
        subtitle: String?, icon: String?, userID: UUID, remove: Bool
    ) {
        localMutationRevision += 1
        lastRefreshAt = nil
        let key = "\(userID)|\(kind.rawValue)|\(itemID)"
        let previous = pendingFavoriteWrites[key]
        let record: LibraryFavoriteRecord?
        if remove {
            storedFavorites.removeAll {
                $0.itemType == kind && $0.itemID == itemID
            }
            record = nil
        } else {
            let added = LibraryFavoriteRecord(
                userID: userID,
                itemType: kind,
                itemID: itemID,
                title: title,
                subtitle: subtitle,
                icon: icon,
                createdAt: Date()
            )
            storedFavorites.insert(added, at: 0)
            record = added
        }
        persistLocal()
        let change = PendingFavoriteChange(
            revision: UUID(), kind: kind, itemID: itemID, record: record
        )
        pendingChanges[key] = change
        persistPendingChanges(for: userID)

        pendingFavoriteWrites[key] = Task {
            // Wait for the preceding write to complete before applying the
            // next requested state of this exact favorite.
            await previous?.value
            // Never dispatch an old account's queued write after switching
            // users; its desired state remains in that account's local queue.
            guard activeUserID == userID,
                  client.auth.currentUser?.id == userID,
                  ATHLTHNetworkAvailability.permitsNetworkAttempt else { return }
            do {
                try await sendChange(change, userID: userID)
                acknowledgeChange(change, key: key, userID: userID)
                guard activeUserID == userID,
                      client.auth.currentUser?.id == userID else { return }
                // One successful item must not hide a different item's
                // outstanding sync failure.
                if pendingChanges.isEmpty { errorMessage = nil }
            } catch {
                guard activeUserID == userID,
                      client.auth.currentUser?.id == userID else { return }
                // Keep the desired change on disk for the next refresh.
                errorMessage = error.localizedDescription
            }
        }
    }

    private func persistLocal() {
        guard let activeUserID else { return }
        AccountLocalStorage.write(
            storedFavorites,
            name: "libraryFavorites",
            userID: activeUserID
        )
    }
}

struct LibraryFavoriteButton: View {
    @EnvironmentObject private var favorites: LibraryFavoritesStore

    let kind: LibraryFavoriteKind
    let itemID: String
    let title: String
    let subtitle: String?
    let icon: String?

    init(
        kind: LibraryFavoriteKind,
        itemID: String,
        title: String,
        subtitle: String? = nil,
        icon: String? = nil
    ) {
        self.kind = kind
        self.itemID = itemID
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
    }

    var body: some View {
        let selected = favorites.isFavorite(
            kind,
            itemID: itemID
        )

        Button {
            favorites.toggle(
                kind,
                itemID: itemID,
                title: title,
                subtitle: subtitle,
                icon: icon
            )
        } label: {
            Image(
                systemName:
                    selected
                        ? "star.fill"
                        : "star"
            )
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(
                selected
                    ? ATHLTHTheme.premiumGold
                    : ATHLTHTheme.mutedText
            )
            .frame(width: 38, height: 38)
            .background(
                Color.white.opacity(0.88),
                in: Circle()
            )
            .overlay {
                Circle()
                    .stroke(
                        Color.black.opacity(0.05),
                        lineWidth: 0.8
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            selected
                ? "Remove from favorites"
                : "Add to favorites"
        )
    }
}

enum TrainingPlanCatalogSessionBlueprint: String, Codable, Hashable {
    case running
    case walking
    case strength
    case mobility
    case recovery
    case custom
    case easyRun = "easy_run"
    case walkRun = "walk_run"
    case tempoRun = "tempo_run"
    case intervalRun = "interval_run"
    case longRun = "long_run"
    case fullBodyA = "full_body_a"
    case fullBodyB = "full_body_b"
    case fullBodyC = "full_body_c"
    // The program-specific recipes remain typed; never silently discard a
    // workout identifier and leave an empty calendar day.
    case upperBody = "upper_body"
    case lowerBody = "lower_body"
    case push
    case pull
    case legs
    case chest
    case back
    case shouldersCore = "shoulders_core"
    case quads
    case glutes
    case arms
    case core
    case home
    case powerSquat = "power_squat"
    case powerBench = "power_bench"
    case powerDeadlift = "power_deadlift"
    case racePaceRun = "race_pace_run"
    case hillRun = "hill_run"
    case hyroxSkills = "hyrox_skills"
    case hyroxCircuit = "hyrox_circuit"

    var kind: WorkoutKind {
        switch self {
        case .walking:
            return .walking
        case .strength, .fullBodyA, .fullBodyB, .fullBodyC,
             .upperBody, .lowerBody, .push, .pull, .legs,
             .chest, .back, .shouldersCore, .quads, .glutes,
             .arms, .core, .home, .powerSquat, .powerBench,
             .powerDeadlift:
            return .strength
        case .mobility:
            return .mobility
        case .recovery:
            return .recovery
        case .custom, .hyroxSkills, .hyroxCircuit:
            return .custom
        default:
            return .running
        }
    }

    var title: String {
        switch self {
        case .running: return "Run"
        case .walking: return "Walk"
        case .strength: return "Strength"
        case .mobility: return "Mobility"
        case .recovery: return "Recovery"
        case .custom: return "Workout"
        case .easyRun: return "Easy Run"
        case .walkRun: return "Run / Walk"
        case .tempoRun: return "Tempo Run"
        case .intervalRun: return "Intervals"
        case .longRun: return "Long Run"
        case .fullBodyA: return "Full Body A"
        case .fullBodyB: return "Full Body B"
        case .fullBodyC: return "Full Body C"
        case .upperBody: return ATHLTHLocalization.choose(english: "Upper Body", norwegian: "Overkropp")
        case .lowerBody: return ATHLTHLocalization.choose(english: "Lower Body", norwegian: "Underkropp")
        case .push: return "Push"
        case .pull: return "Pull"
        case .legs: return ATHLTHLocalization.choose(english: "Leg Day", norwegian: "Bein")
        case .chest: return ATHLTHLocalization.choose(english: "Chest & Triceps", norwegian: "Bryst og triceps")
        case .back: return ATHLTHLocalization.choose(english: "Back & Biceps", norwegian: "Rygg og biceps")
        case .shouldersCore: return ATHLTHLocalization.choose(english: "Shoulders & Core", norwegian: "Skuldre og kjerne")
        case .quads: return ATHLTHLocalization.choose(english: "Quads", norwegian: "Fremside lår")
        case .glutes: return ATHLTHLocalization.choose(english: "Glutes & Hamstrings", norwegian: "Sete og bakside lår")
        case .arms: return ATHLTHLocalization.choose(english: "Arms", norwegian: "Armer")
        case .core: return ATHLTHLocalization.choose(english: "Core", norwegian: "Kjerne")
        case .home: return ATHLTHLocalization.choose(english: "Home Strength", norwegian: "Hjemmestyrke")
        case .powerSquat: return ATHLTHLocalization.choose(english: "Squat Focus", norwegian: "Knebøyfokus")
        case .powerBench: return ATHLTHLocalization.choose(english: "Bench Focus", norwegian: "Benkpressfokus")
        case .powerDeadlift: return ATHLTHLocalization.choose(english: "Deadlift Focus", norwegian: "Markløftfokus")
        case .racePaceRun: return ATHLTHLocalization.choose(english: "Race-pace Practice", norwegian: "Konkurransetempo")
        case .hillRun: return ATHLTHLocalization.choose(english: "Hill Repeats", norwegian: "Bakkeintervaller")
        case .hyroxSkills: return ATHLTHLocalization.choose(english: "Hybrid Station Skills", norwegian: "Hybrid stasjonsteknikk")
        case .hyroxCircuit: return ATHLTHLocalization.choose(english: "Hybrid Circuit", norwegian: "Hybrid sirkeløkt")
        }
    }

    func durationMinutes(
        week: Int,
        totalWeeks: Int
    ) -> Int {
        let week = max(week, 1)
        let totalWeeks = max(totalWeeks, 1)
        let deload = week.isMultiple(of: 4) && week < totalWeeks
        let taper =
            totalWeeks >= 12 &&
            week >= totalWeeks - 1

        let value: Int
        switch self {
        case .easyRun, .running:
            value = 35 + min((week - 1) * 2, 25)
        case .walkRun:
            value = 30 + min((week - 1) * 3, 20)
        case .tempoRun:
            value = 35 + min((week - 1) * 2, 25)
        case .intervalRun:
            value = 35 + min((week - 1) * 2, 20)
        case .longRun:
            value = 50 + min((week - 1) * 5, 80)
        case .walking:
            value = 45
        case .strength, .fullBodyA, .fullBodyB, .fullBodyC, .upperBody,
             .lowerBody, .push, .pull, .legs, .chest, .back, .quads, .glutes, .arms:
            value = 50
        case .shouldersCore, .home:
            value = 40
        case .core:
            value = 30
        case .powerSquat, .powerBench, .powerDeadlift:
            value = 55
        case .racePaceRun, .hillRun:
            value = 45 + min((week - 1), 12)
        case .hyroxSkills:
            value = 45
        case .hyroxCircuit:
            value = 60
        case .mobility:
            value = 25
        case .recovery:
            value = 30
        case .custom:
            value = 45
        }

        if taper {
            return max(Int(Double(value) * 0.72), 25)
        }

        if deload {
            return max(Int(Double(value) * 0.82), 25)
        }

        return value
    }

    func note(
        week: Int,
        totalWeeks: Int
    ) -> String? {
        if totalWeeks >= 12 && week >= totalWeeks - 1 {
            return "Taper week · keep the effort controlled."
        }

        if week.isMultiple(of: 4) && week < totalWeeks {
            return "Deload week · absorb the previous training block."
        }

        switch self {
        case .easyRun:
            return "Conversational effort. Keep this genuinely easy."
        case .walkRun:
            return "Alternate comfortable running and walking as needed."
        case .tempoRun:
            return "Controlled quality work. Finish with something left."
        case .intervalRun:
            return "Quality intervals with easy recovery between efforts."
        case .longRun:
            return "Build endurance at an easy, sustainable effort."
        case .fullBodyA, .fullBodyB, .fullBodyC, .upperBody, .lowerBody,
             .push, .pull, .legs, .chest, .back, .quads, .glutes,
             .arms, .core, .home:
            return "Strength recipe with complete sets, repetitions and recovery. Adjust to your level."
        case .powerSquat, .powerBench, .powerDeadlift:
            return "Focus on technique and controlled effort; do not test a maximum during normal training."
        case .hyroxSkills, .hyroxCircuit:
            return "Practice station transitions with manageable loads and technique before speed."
        case .racePaceRun:
            return "Controlled race-pace intervals. Calibrate effort to your current fitness."
        case .hillRun:
            return "Run uphill with good form and recover easily downhill."
        default:
            return nil
        }
    }
}

struct TrainingPlanCatalogEntry: Identifiable, Codable, Hashable {
    let id: UUID
    let slug: String
    let title: String
    let summary: String
    let category: String
    let goal: String
    let level: String
    let durationWeeks: Int
    let sessionsPerWeek: Int
    let workoutPattern: [String]
    let tags: [String]
    let sortOrder: Int
    let catalogVersion: Int

    enum CodingKeys: String, CodingKey {
        case id
        case slug
        case title
        case summary
        case category
        case goal
        case level
        case durationWeeks = "duration_weeks"
        case sessionsPerWeek = "sessions_per_week"
        case workoutPattern = "workout_pattern"
        case tags
        case sortOrder = "sort_order"
        case catalogVersion = "catalog_version"
    }

    /// One shared weekday preset for the plan picker and actual scheduler.
    /// Never display a different number of days than the engine can save.
    static func defaultDayIndexes(for sessionsPerWeek: Int) -> [Int] {
        switch sessionsPerWeek {
        case 1: return [3]
        case 2: return [2, 5]
        case 3: return [2, 4, 6]
        case 4: return [1, 3, 5, 7]
        case 5: return [1, 2, 4, 5, 7]
        case 6: return [1, 2, 3, 4, 5, 6]
        case 7: return [1, 2, 3, 4, 5, 6, 7]
        default: return []
        }
    }

    var sessionBlueprints: [TrainingPlanCatalogSessionBlueprint] {
        workoutPattern.compactMap(
            TrainingPlanCatalogSessionBlueprint.init(rawValue:)
        )
    }

    /// Do not silently drop an unrecognized catalog activity and then
    /// fabricate a different training plan when scheduling it.
    var hasCompleteWorkoutPattern: Bool {
        (1...52).contains(durationWeeks) &&
        (1...7).contains(sessionsPerWeek) &&
        workoutPattern.count == sessionBlueprints.count &&
        workoutPattern.count == sessionsPerWeek
    }

    var workoutKinds: [WorkoutKind] {
        sessionBlueprints.map(\.kind)
    }

    /// Derive the plan type from the actual programmed sessions.
    var trainingTypeTitle: String {
        let kinds = Set(workoutKinds)
        let cardio = kinds.contains(.running) || kinds.contains(.walking)
        let strength = kinds.contains(.strength)
        if category == "hybrid" || kinds.contains(.custom) || (cardio && strength) {
            return ATHLTHLocalization.choose(english: "Running + strength", norwegian: "Løping og styrke")
        }
        if strength {
            return ATHLTHLocalization.choose(english: "Strength plan", norwegian: "Styrkeplan")
        }
        if kinds.contains(.running) {
            return ATHLTHLocalization.choose(english: "Running plan", norwegian: "Løpeplan")
        }
        if kinds.contains(.walking) {
            return ATHLTHLocalization.choose(english: "Walking plan", norwegian: "Gåplan")
        }
        return ATHLTHLocalization.choose(english: "Training plan", norwegian: "Treningsplan")
    }

    var trainingTypeIcon: String {
        let kinds = Set(workoutKinds)
        if category == "hybrid" || kinds.contains(.custom) ||
           (kinds.contains(.strength) &&
            (kinds.contains(.running) || kinds.contains(.walking))) {
            return "figure.run.square.stack.fill"
        }
        if kinds.contains(.strength) { return "dumbbell.fill" }
        if kinds.contains(.walking) && !kinds.contains(.running) {
            return "figure.walk"
        }
        return "figure.run"
    }

    var sessionOutline: String {
        let titles = sessionBlueprints.prefix(sessionsPerWeek).map(\.title)
        return titles.isEmpty ? goal : titles.prefix(3).joined(separator: " · ")
    }

    /// A muscle filter means the plan explicitly names that muscle as a focus
    /// in its editorial tags, title or programmed session names. Do not
    /// advertise generic strength plans as specialized muscle plans.
    func explicitlyTargets(_ muscle: ExerciseMuscleGroup) -> Bool {
        let text = (tags + workoutPattern + [slug, title, goal])
            .joined(separator: " ")
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        let aliases: [String]
        switch muscle {
        case .chest: aliases = ["chest", "bryst", "pecs"]
        case .back: aliases = ["back", "rygg", "pull"]
        case .shoulders: aliases = ["shoulders", "skuldre", "delts"]
        case .biceps: aliases = ["biceps"]
        case .triceps: aliases = ["triceps"]
        case .forearms: aliases = ["forearms", "underarmer"]
        case .core: aliases = ["core", "kjerne", "mage"]
        case .glutes: aliases = ["glutes", "sete"]
        case .quads: aliases = ["quads", "quadriceps", "fremside lår", "forside lår"]
        case .hamstrings: aliases = ["hamstrings", "bakside lår"]
        case .calves: aliases = ["calves", "legger"]
        }
        return aliases.contains { text.localizedStandardContains($0) }
    }

    var categoryTitle: String {
        switch category {
        case "muscle_focus":
            return ATHLTHLocalization.choose(english: "Muscle focus", norwegian: "Muskelgrupper")
        case "competition":
            return ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse")
        case "general_fitness":
            return ATHLTHLocalization.choose(english: "General fitness", norwegian: "Hverdagsform")
        case "strength": return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case "running": return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case "hybrid": return "Hybrid"
        default: return category.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// Local plans never disappear when the published server collection is
    /// unavailable or smaller; exact-slug server items are kept once.
    static var bundledCatalog: [TrainingPlanCatalogEntry] {
        fallbackCatalog + ATHLTHZonedPlanLibrary.catalogEntries + ATHLTHCuratedTrainingPlans.entries + ATHLTHGymCoachStrengthLibrary.catalogEntries
    }

    var usesCompetitionTaper: Bool {
        category == "competition" || ["marathon-build", "half-marathon-foundation"].contains(slug)
    }
}

@MainActor
final class TrainingPlanLibraryStore: ObservableObject {
    @Published private(set) var entries: [TrainingPlanCatalogEntry] =
        TrainingPlanCatalogEntry.bundledCatalog
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let client: SupabaseClient
    private var loadedRemote = false

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    /// Malformed or duplicated remote plans must not hide a working bundled
    /// plan with the same slug, nor appear as runnable catalog entries.
    /// Changes to this rule require full build, iPhone, iPad, hybrid and
    /// backend regression coverage on the exact release commit.
    static func mergeValidatedCatalog(
        remote: [TrainingPlanCatalogEntry]
    ) -> [TrainingPlanCatalogEntry] {
        let bundled = TrainingPlanCatalogEntry.bundledCatalog
        let bundledIDs = Dictionary(
            bundled.map { ($0.id, $0.slug) },
            uniquingKeysWith: { existing, _ in existing }
        )
        let bundledBySlug = Dictionary(
            bundled.map { ($0.slug, $0) },
            uniquingKeysWith: { existing, _ in existing }
        )
        var seenIDs = Set<UUID>()
        var seenSlugs = Set<String>()
        let validRemote = remote.filter { candidate in
            candidate.hasCompleteWorkoutPattern &&
            (1...52).contains(candidate.durationWeeks) &&
            !candidate.slug.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            // Never allow a different remote slug to steal an ID owned by
            // one of the built-in plans. Existing saved plans use this UUID.
            (bundledIDs[candidate.id] == nil || bundledIDs[candidate.id] == candidate.slug) &&
            // Built-in identity includes its workout recipe and time frame.
            // If those change, the remote edition needs a new slug rather
            // than misleading existing schedules that carry this identity.
            (bundledBySlug[candidate.slug].map { local in
                // Favorites, saved copies and histories refer to this UUID,
                // so even a cosmetically identical remote replacement must
                // keep the exact source identity.
                local.id == candidate.id &&
                local.durationWeeks == candidate.durationWeeks &&
                local.sessionsPerWeek == candidate.sessionsPerWeek &&
                local.workoutPattern == candidate.workoutPattern
            } ?? true)
        }.sorted {
            if $0.catalogVersion != $1.catalogVersion {
                return $0.catalogVersion > $1.catalogVersion
            }
            return $0.sortOrder < $1.sortOrder
        }.filter { plan in
            guard !seenIDs.contains(plan.id),
                  !seenSlugs.contains(plan.slug) else { return false }
            seenIDs.insert(plan.id)
            seenSlugs.insert(plan.slug)
            return true
        }
        let local = bundled.filter { plan in
            guard !seenIDs.contains(plan.id),
                  !seenSlugs.contains(plan.slug) else { return false }
            seenIDs.insert(plan.id)
            seenSlugs.insert(plan.slug)
            return true
        }
        return (validRemote + local).sorted {
            $0.sortOrder == $1.sortOrder
                ? $0.title < $1.title : $0.sortOrder < $1.sortOrder
        }
    }

    func refresh(force: Bool = false) async {
        if loadedRemote && !force { return }
        guard !isLoading else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            let remote: [TrainingPlanCatalogEntry] =
                try await client
                    .from("training_plan_catalog")
                    .select(
                        "id,slug,title,summary,category,goal,level,duration_weeks,sessions_per_week,workout_pattern,tags,sort_order,catalog_version"
                    )
                    .eq("is_published", value: true)
                    .order("sort_order", ascending: true)
                    .execute()
                    .value

            guard !Task.isCancelled else { return }
            let merged = Self.mergeValidatedCatalog(remote: remote)
            if entries != merged { entries = merged }
            loadedRemote = true
            if errorMessage != nil { errorMessage = nil }
        } catch {
            // Keep all local plans available even without the database.
            guard !Task.isCancelled else { return }
            if !loadedRemote {
                let bundled = TrainingPlanCatalogEntry.bundledCatalog
                if entries != bundled { entries = bundled }
            }
            if errorMessage != error.localizedDescription {
                errorMessage = error.localizedDescription
            }
        }
    }
}

extension TrainingPlanCatalogEntry {
    static let fallbackCatalog: [TrainingPlanCatalogEntry] = [
        TrainingPlanCatalogEntry(
            id: UUID(uuidString: "B1000000-0000-0000-0000-000000000001")!,
            slug: "first-5k",
            title: "First 5K",
            summary: "An approachable 8-week run plan that builds consistency before speed.",
            category: "running",
            goal: "Complete a comfortable 5K",
            level: "Beginner",
            durationWeeks: 8,
            sessionsPerWeek: 3,
            workoutPattern: ["walk_run", "easy_run", "long_run"],
            tags: ["5k", "running", "beginner"],
            sortOrder: 10,
            catalogVersion: 2
        ),
        TrainingPlanCatalogEntry(
            id: UUID(uuidString: "B1000000-0000-0000-0000-000000000002")!,
            slug: "10k-builder",
            title: "10K Builder",
            summary: "Build aerobic volume with running plus one supporting strength session each week.",
            category: "running",
            goal: "Build toward 10K",
            level: "Intermediate",
            durationWeeks: 10,
            sessionsPerWeek: 4,
            workoutPattern: ["easy_run", "tempo_run", "strength", "long_run"],
            tags: ["10k", "running", "strength"],
            sortOrder: 20,
            catalogVersion: 2
        ),
        TrainingPlanCatalogEntry(
            id: UUID(uuidString: "B1000000-0000-0000-0000-000000000003")!,
            slug: "half-marathon-foundation",
            title: "Half Marathon Foundation",
            summary: "A balanced 12-week structure with easy running, long-run volume and strength support.",
            category: "running",
            goal: "Half marathon",
            level: "Intermediate",
            durationWeeks: 12,
            sessionsPerWeek: 4,
            workoutPattern: ["easy_run", "strength", "tempo_run", "long_run"],
            tags: ["half-marathon", "running"],
            sortOrder: 30,
            catalogVersion: 2
        ),
        TrainingPlanCatalogEntry(
            id: UUID(uuidString: "B1000000-0000-0000-0000-000000000004")!,
            slug: "marathon-build",
            title: "Marathon Build",
            summary: "A 16-week endurance structure for runners ready for higher weekly volume.",
            category: "running",
            goal: "Marathon",
            level: "Advanced",
            durationWeeks: 16,
            sessionsPerWeek: 5,
            workoutPattern: ["easy_run", "strength", "interval_run", "easy_run", "long_run"],
            tags: ["marathon", "running"],
            sortOrder: 40,
            catalogVersion: 2
        ),
        TrainingPlanCatalogEntry(
            id: UUID(uuidString: "B1000000-0000-0000-0000-000000000005")!,
            slug: "strength-foundations",
            title: "Strength Foundations",
            summary: "Three full-body sessions each week with room to customize exercises and progression.",
            category: "strength",
            goal: "Build strength",
            level: "Beginner",
            durationWeeks: 8,
            sessionsPerWeek: 3,
            workoutPattern: ["full_body_a", "full_body_b", "full_body_c"],
            tags: ["strength", "full-body"],
            sortOrder: 50,
            catalogVersion: 2
        ),
        TrainingPlanCatalogEntry(
            id: UUID(uuidString: "B1000000-0000-0000-0000-000000000006")!,
            slug: "hybrid-foundation",
            title: "Hybrid Foundation",
            summary: "Two running and two strength sessions each week for balanced all-round fitness.",
            category: "hybrid",
            goal: "General fitness",
            level: "All levels",
            durationWeeks: 8,
            sessionsPerWeek: 4,
            workoutPattern: ["easy_run", "full_body_a", "tempo_run", "full_body_b"],
            tags: ["hybrid", "running", "strength"],
            sortOrder: 60,
            catalogVersion: 2
        )
    ]
}

/// Plan collections: catalog and owned plans share one place. A separate
/// Favorites shortcut opens a dedicated catalog list with a fixed star filter.
struct TrainingPlanLibrarySheet: View {
    enum Section: String, Hashable {
        case library
        case mine
    }

    @Environment(\.dismiss) private var dismiss
    var favoritePlansOnly = false
    var onOpenSavedPlan: ((UUID) -> Void)? = nil
    @State private var selectedSection: Section = .library

    private var sectionIndex: Binding<Int> {
        Binding(
            get: { selectedSection == .library ? 0 : 1 },
            set: { selectedSection = $0 == 1 ? .mine : .library }
        )
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !favoritePlansOnly {
                    ATHLTHLibraryGlossyTabRow(
                        titles: [
                            tr("Library plans", "Bibliotekets planer"),
                            tr("My plans", "Mine planer")
                        ],
                        selection: sectionIndex,
                        identifiers: [
                            "training-plan-sheet-library",
                            "training-plan-sheet-mine"
                        ]
                    )
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    .accessibilityLabel(tr("Choose plan collection", "Velg plansamling"))
                }

                if favoritePlansOnly {
                    TrainingPlanLibraryView(onPlanCreated: { dismiss() },
                                            favoritePlansOnly: true)
                } else if selectedSection == .library {
                    TrainingPlanLibraryView(onPlanCreated: { dismiss() })
                } else if let onOpenSavedPlan {
                    MyTrainingPlansLibraryView(onOpenPlan: { planID in
                        dismiss()
                        onOpenSavedPlan(planID)
                    })
                } else {
                    MyTrainingPlansLibraryView()
                }
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                        .fontWeight(.medium)
                }
            }
        }
    }
}

struct TrainingPlanLibraryView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore

    var onPlanCreated: (() -> Void)? = nil
    /// Dedicated Favorites view only. Not exposed as a catalog list filter.
    var favoritePlansOnly = false

    @StateObject private var catalog = TrainingPlanLibraryStore()
    @State private var planFilterMemo = ATHLTHProjectionMemo<PlanFilterKey, [TrainingPlanCatalogEntry]>()
    @State private var query = ""
    @State private var selectedCategory = "all"
    @State private var selectedMuscle: ExerciseMuscleGroup?
    @State private var sessionsPerWeekFilter: Int?
    @State private var weeklySortAscending: Bool?
    @State private var searchExpanded = false

    init(onPlanCreated: (() -> Void)? = nil, favoritePlansOnly: Bool = false, initialQuery: String = "") {
        self.onPlanCreated = onPlanCreated
        self.favoritePlansOnly = favoritePlansOnly
        _query = State(initialValue: initialQuery)
        _searchExpanded = State(initialValue: !initialQuery.isEmpty)
    }
    @State private var visibleLimit = ATHLTHLibraryPagination.pageSize
    @State private var visibleStartIndex = 0
    @State private var alphabetJumpRevision = 0
    @State private var displayMode: ATHLTHLibraryDisplayMode = .list
    @State private var preferredColumns = 0
    @State private var libraryViewWidth: CGFloat = 390
    @FocusState private var searchFocused: Bool

    private let ink = ATHLTHTrainDesign.ink
    private let muted = ATHLTHTrainDesign.secondary
    private let bronze = ATHLTHTrainDesign.bronze
    private let canvas = ATHLTHTrainDesign.canvas

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var sessionsPerWeekOptions: [Int] {
        Array(Set(catalog.entries.map(\.sessionsPerWeek))).sorted()
    }

    private var categories: [String] {
        let available = Set(catalog.entries.map(\.category))
        let preferred = [
            "running", "strength", "hybrid", "competition",
            "general_fitness", "muscle_focus"
        ]
        return ["all"] + preferred.filter { available.contains($0) } +
            available.subtracting(preferred).sorted()
    }

    private func categoryTitle(_ category: String) -> String {
        switch category {
        case "all": return tr("All", "Alle")
        case "running": return tr("Running", "Løping")
        case "strength": return tr("Strength", "Styrke")
        case "hybrid": return "Hybrid"
        case "competition": return tr("Competition", "Konkurranse")
        case "general_fitness": return tr("Everyday fitness", "Hverdagsform")
        case "muscle_focus": return tr("Muscle focus", "Muskelgrupper")
        default:
            return catalog.entries.first(where: { $0.category == category })?
                .categoryTitle ?? category
        }
    }

    private func categoryIcon(_ category: String) -> String {
        switch category {
        case "all": return "square.grid.2x2"
        case "running": return "figure.run"
        case "strength", "muscle_focus": return "dumbbell"
        case "hybrid": return "figure.mixed.cardio"
        case "competition": return "trophy"
        case "general_fitness": return "heart"
        default: return "square.stack"
        }
    }

    /// Workout-aware photography, not five broad-category images reused
    /// for every training plan. All assets are bundled and work offline.
    private func categoryArtwork(_ entry: TrainingPlanCatalogEntry) -> String {
        ATHLTHPlanWorkoutArtwork.asset(for: entry)
    }

    private func localizedLevel(_ level: String) -> String {
        switch level.lowercased() {
        case "beginner", "novice": return tr("Beginner", "Nybegynner")
        case "intermediate": return tr("Intermediate", "Middels")
        case "advanced": return tr("Advanced", "Avansert")
        case "expert": return tr("Expert", "Erfaren")
        default: return level
        }
    }


    private var filterCount: Int {
        (selectedMuscle == nil ? 0 : 1) +
        (sessionsPerWeekFilter == nil ? 0 : 1) +
        (weeklySortAscending == nil ? 0 : 1)
    }

    private struct PlanFilterKey: Equatable {
        let owner: UUID
        let entries: [TrainingPlanCatalogEntry]
        let favorites: [LibraryFavoriteRecord]
        let filters: String
        let norwegian: Bool
    }

    private var filteredEntries: [TrainingPlanCatalogEntry] {
        let key = PlanFilterKey(owner: session.profile.userID, entries: catalog.entries,
            favorites: favoritePlansOnly ? favorites.favorites : [],
            filters: pageFilterKey, norwegian: ATHLTHLocalization.isNorwegian)
        return planFilterMemo.value(for: key) { calculateFilteredEntries() }
    }

    private func calculateFilteredEntries() -> [TrainingPlanCatalogEntry] {
        let signpost = ATHLTHPerformance.begin("PlanCatalogFilter")
        defer { ATHLTHPerformance.end("PlanCatalogFilter", id: signpost) }
        let cleanQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = catalog.entries.filter { entry in
            // Reject cheap filters before deriving session blueprints or
            // localized search text. An empty query needs no search text.
            guard selectedCategory == "all" || entry.category == selectedCategory,
                  sessionsPerWeekFilter == nil || entry.sessionsPerWeek == sessionsPerWeekFilter,
                  !favoritePlansOnly || favorites.isFavorite(.plan, itemID: entry.id.uuidString),
                  selectedMuscle.map({ entry.explicitlyTargets($0) }) ?? true
            else { return false }
            guard !cleanQuery.isEmpty else { return true }
            return ATHLTHWorkoutSearch.matches(
                cleanQuery,
                texts: [entry.title, entry.summary, entry.goal, entry.level,
                        entry.categoryTitle, entry.sessionOutline,
                        entry.tags.joined(separator: " ")]
            )
        }

        // Alphabetize the full filtered catalog, not just the first 50.
        // Weekly-frequency sorting remains available only when explicitly
        // chosen in the filters; title is the deterministic tie-breaker.
        let alphabetical = ATHLTHLibraryAlphabetSort.sorted(results) { $0.title }
        guard let weeklySortAscending else { return alphabetical }
        return alphabetical.sorted { left, right in
            if left.sessionsPerWeek != right.sessionsPerWeek {
                return weeklySortAscending
                    ? left.sessionsPerWeek < right.sessionsPerWeek
                    : left.sessionsPerWeek > right.sessionsPerWeek
            }
            return left.title.compare(
                right.title,
                options: [.caseInsensitive, .numeric],
                locale: ATHLTHExerciseAlphabet.locale
            ) == .orderedAscending
        }
    }


    private var pageFilterKey: String {
        [query, selectedCategory, selectedMuscle?.rawValue ?? "",
         sessionsPerWeekFilter.map(String.init) ?? "",
         weeklySortAscending.map(String.init) ?? "",
         String(favoritePlansOnly)].joined(separator: "|")
    }

    var body: some View {
        let results = filteredEntries
        let listedEntries = ATHLTHLibraryAlphabetWindow.visible(
            results, start: visibleStartIndex, limit: visibleLimit
        )
        let alphabet = ATHLTHLibraryAlphabetLookup(
            items: results, id: { $0.id }, title: { $0.title }
        )
        return ZStack(alignment: .trailing) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Text(tr("\(results.count) plans", "\(results.count) planer"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink)

                        Spacer(minLength: 4)

                        Button { searchExpanded.toggle() } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(ink)
                                .frame(width: 38, height: 38)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("Search plans", "Søk i planer"))

                        ATHLTHLibraryDisplayPicker(
                            selection: $displayMode,
                            columns: $preferredColumns,
                            additionalMenuContent: { AnyView(catalogFilterActions) },
                            additionalFilterCount: filterCount
                        )
                    }
                    if searchExpanded || !query.isEmpty { inlineSearch }
                    categoryStrip
                        .padding(.trailing, -(alphabet.targets.isEmpty ? 18 : 42))
                        .id("all-training-plans")



                    if results.isEmpty {
                        ContentUnavailableView(
                            favoritePlansOnly
                                ? tr("No favorite plans yet", "Ingen favorittplaner ennå")
                                : tr("No plans found", "Fant ingen treningsplaner"),
                            systemImage: favoritePlansOnly
                                ? "star" : "calendar.badge.exclamationmark",
                            description: Text(favoritePlansOnly
                                ? tr("Mark a library plan with a star to save it here.",
                                     "Trykk på stjernen på en plan i biblioteket for å lagre den her.")
                                : tr("Try a different search or remove a filter.",
                                     "Prøv et annet søk eller fjern et filter."))
                        )
                        .padding(.top, 20)
                        .frame(maxWidth: .infinity)
                    } else {
                        LazyVGrid(
                            columns: ATHLTHLibraryResponsiveLayout.columns(
                                mode: displayMode,
                                width: libraryViewWidth,
                                reservedHorizontalSpace: 36,
                                accessibilityText: dynamicTypeSize.isAccessibilitySize,
                                preferredColumns: preferredColumns
                            ),
                            spacing: 10
                        ) {
                            ForEach(listedEntries) { entry in
                                Group {
                                    if displayMode == .grid {
                                        planGridItem(entry)
                                    } else {
                                        planListItem(entry)
                                    }
                                }
                                .id(entry.id)
                                .onAppear {
                                    let end = min(results.count, visibleStartIndex + visibleLimit)
                                    let start = max(visibleStartIndex, end - 12)
                                    guard start >= 0, start < end, end < results.count,
                                          results[start..<end].contains(where: { $0.id == entry.id }) else { return }
                                    visibleLimit += ATHLTHLibraryPagination.pageSize
                                }
                            }
                        }
                        ATHLTHLibraryLoadMoreButton(
                            shown: listedEntries.count,
                            total: ATHLTHLibraryAlphabetWindow.remaining(
                                total: results.count, start: visibleStartIndex
                            )
                        ) {
                            visibleLimit += ATHLTHLibraryPagination.pageSize
                        }
                    }
                }
                .padding(.leading, 18)
                .padding(.trailing, alphabet.targets.isEmpty ? 18 : 42)
                .padding(.top, 18)
                .padding(.bottom, 44)
                .frame(maxWidth: .infinity)
            }
            // Force the list back to the first visible item after an
            // A–Å jump, including targets beyond the initial 50 plans.
            .id(alphabetJumpRevision)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top < -28
            } action: { _, isPulling in
                if isPulling { searchExpanded = true }
            }

            if !alphabet.targets.isEmpty {
                ATHLTHExerciseAlphabetIndex(targets: alphabet.targets) { target in
                    guard let index = alphabet.index(for: target) else { return }
                    visibleStartIndex = index
                    visibleLimit = ATHLTHLibraryPagination.pageSize
                    alphabetJumpRevision += 1
                }
                .padding(.trailing, 6)
                .zIndex(2)
                .accessibilityIdentifier("training-plans-alphabet-index")
            }
        }
        .background(canvas.ignoresSafeArea())
        .onChange(of: pageFilterKey) { _, _ in
            // Keep the search field mounted while filtering on each word.
            // Scroll identity changes only for an explicit A–Å letter jump.
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .navigationTitle(favoritePlansOnly
            ? tr("Favorite plans", "Favorittplaner")
            : tr("Plans", "Planer"))
        .navigationBarTitleDisplayMode(.inline)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
            libraryViewWidth = width
        }
        .onAppear {
            displayMode = .load(userID: session.profile.userID)
            preferredColumns = ATHLTHLibraryColumnPreference.load(
                userID: session.profile.userID
            )
        }
        .onChange(of: session.profile.userID) { _, userID in
            displayMode = .load(userID: userID)
            preferredColumns = ATHLTHLibraryColumnPreference.load(userID: userID)
        }
        .onChange(of: displayMode) { _, value in
            value.save(userID: session.profile.userID)
        }
        .onChange(of: preferredColumns) { _, value in
            ATHLTHLibraryColumnPreference.save(value, userID: session.profile.userID)
        }
        .task {
            async let plans: Void = catalog.refresh()
            async let saved: Void = favorites.refresh()
            _ = await (plans, saved)
        }
        .refreshable {
            async let plans: Void = catalog.refresh(force: true)
            async let saved: Void = favorites.refresh(force: true)
            _ = await (plans, saved)
        }
    }


    private var inlineSearch: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(ink)
                .accessibilityHidden(true)

            TextField(
                tr("Search plans, goals or workouts",
                   "Søk etter planer, mål eller økter"),
                text: $query
            )
            .font(.subheadline)
            .foregroundStyle(ink)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .focused($searchFocused)
            .accessibilityLabel(tr("Search training plans", "Søk i treningsplaner"))

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(muted)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Clear search", "Tøm søk"))
            }
        }
        .padding(.horizontal, 17)
        .frame(minHeight: 54)
        .background(Color.white.opacity(0.85),
                    in: RoundedRectangle(cornerRadius: 21))
        .overlay {
            RoundedRectangle(cornerRadius: 21)
                .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.55),
                              lineWidth: 0.8)
                .allowsHitTesting(false)
        }
    }

    private var categoryStrip: some View {
        HStack(spacing: 8) {
            if selectedCategory != "all" {
                categoryButton(selectedCategory)
                    .fixedSize(horizontal: true, vertical: false)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(categories.filter {
                        selectedCategory == "all" || $0 != selectedCategory
                    }, id: \.self) { category in
                        categoryButton(category)
                    }
                }
                .padding(.trailing, 42)
            }
            .id(selectedCategory)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
    }

    private func categoryButton(_ category: String) -> some View {
        let selected = selectedCategory == category
        return Button {
            searchFocused = false
            selectedCategory = ATHLTHLibraryFilterLayout.toggled(selectedCategory, category, all: "all")
            selectedMuscle = nil
            sessionsPerWeekFilter = nil
            weeklySortAscending = nil
        } label: {
            HStack(spacing: 6) {
                Label(categoryTitle(category), systemImage: categoryIcon(category))
                if selected && category != "all" {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .athlthLibraryFilterChrome(selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("training-plans-category-" + category)
    }

    @ViewBuilder
    private var catalogFilterActions: some View {
            Menu(tr("Muscle group", "Muskelgruppe")) {
                Button {
                    selectedMuscle = nil
                } label: {
                    if selectedMuscle == nil {
                        Label(tr("All muscle groups", "Alle muskelgrupper"),
                              systemImage: "checkmark")
                    } else {
                        Text(tr("All muscle groups", "Alle muskelgrupper"))
                    }
                }
                ForEach(ExerciseMuscleGroup.allCases) { muscle in
                    Button {
                        selectedMuscle = selectedMuscle == muscle ? nil : muscle
                    } label: {
                        if selectedMuscle == muscle {
                            Label(muscle.title, systemImage: "checkmark")
                        } else {
                            Text(muscle.title)
                        }
                    }
                }
            }
            Menu(tr("Sessions per week", "Økter per uke")) {
                Button {
                    sessionsPerWeekFilter = nil
                } label: {
                    if sessionsPerWeekFilter == nil {
                        Label(tr("All", "Alle"), systemImage: "checkmark")
                    } else {
                        Text(tr("All", "Alle"))
                    }
                }
                ForEach(sessionsPerWeekOptions, id: \.self) { count in
                    Button {
                        sessionsPerWeekFilter = sessionsPerWeekFilter == count ? nil : count
                    } label: {
                        if sessionsPerWeekFilter == count {
                            Label(tr("\(count) / week", "\(count) / uke"),
                                  systemImage: "checkmark")
                        } else {
                            Text(tr("\(count) / week", "\(count) / uke"))
                        }
                    }
                }
            }
            Menu(tr("Sort by", "Sorter etter")) {
                Button {
                    weeklySortAscending = nil
                } label: {
                    if weeklySortAscending == nil {
                        Label(tr("Recommended order", "Anbefalt rekkefølge"),
                              systemImage: "checkmark")
                    } else {
                        Text(tr("Recommended order", "Anbefalt rekkefølge"))
                    }
                }
                Button {
                    weeklySortAscending = weeklySortAscending == true ? nil : true
                } label: {
                    if weeklySortAscending == true {
                        Label(tr("Fewest sessions first", "Færrest økter først"),
                              systemImage: "checkmark")
                    } else {
                        Text(tr("Fewest sessions first", "Færrest økter først"))
                    }
                }
                Button {
                    weeklySortAscending = weeklySortAscending == false ? nil : false
                } label: {
                    if weeklySortAscending == false {
                        Label(tr("Most sessions first", "Flest økter først"),
                              systemImage: "checkmark")
                    } else {
                        Text(tr("Most sessions first", "Flest økter først"))
                    }
                }
            }
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                selectedCategory != "all" || selectedMuscle != nil ||
                filterCount > 0 {
                Divider()
                Button {
                    query = ""
                    selectedCategory = "all"
                    selectedMuscle = nil
                    sessionsPerWeekFilter = nil
                    weeklySortAscending = nil
                } label: {
                    Label(tr("Reset filters", "Nullstill filtre"),
                          systemImage: "arrow.counterclockwise")
                }
            }
    }

    private func planGridItem(_ entry: TrainingPlanCatalogEntry) -> some View {
        ZStack(alignment: .topTrailing) {
            ATHLTHStudioLibraryDetailLink(id: entry.id.uuidString) {
                TrainingPlanCatalogDetailView(
                    entry: entry, onPlanCreated: onPlanCreated
                )
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    GeometryReader { bounds in
                        Image(categoryArtwork(entry))
                            .resizable()
                            .scaledToFill()
                            .frame(width: bounds.size.width, height: bounds.size.height)
                            .clipped()
                    }
                    .frame(height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)
                    Text(entry.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(
                        tr("\(entry.durationWeeks) weeks · \(entry.sessionsPerWeek) sessions/week",
                           "\(entry.durationWeeks) uker · \(entry.sessionsPerWeek) økter/uke")
                    )
                    .font(.caption)
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.77)

                    HStack(spacing: 6) {
                        Image(systemName: entry.trainingTypeIcon)
                            .font(.system(size: 10, weight: .semibold))
                        Text(entry.trainingTypeTitle)
                            .lineLimit(1)
                        Text("·")
                            .foregroundStyle(muted)
                        Text(localizedLevel(entry.level))
                            .lineLimit(1)
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(bronze)
                    .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }
                .padding(11)
                .frame(maxWidth: .infinity, minHeight: 198, alignment: .topLeading)
                .background(.white, in: RoundedRectangle(cornerRadius: 19))
            }
            .buttonStyle(.plain)

            LibraryFavoriteButton(
                kind: .plan,
                itemID: entry.id.uuidString,
                title: entry.title,
                subtitle: "\(entry.durationWeeks) weeks · \(entry.level)",
                icon: "calendar.badge.clock"
            )
            .padding(6)
        }
    }

    private func planListItem(_ entry: TrainingPlanCatalogEntry) -> some View {
        ZStack(alignment: .topTrailing) {
            ATHLTHStudioLibraryDetailLink(id: entry.id.uuidString) {
                TrainingPlanCatalogDetailView(
                    entry: entry, onPlanCreated: onPlanCreated
                )
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    GeometryReader { geometry in
                        Image(categoryArtwork(entry))
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width,
                                   height: geometry.size.height)
                            .clipped()
                    }
                    .frame(width: dynamicTypeSize.isAccessibilitySize ? 83 : 92,
                           height: dynamicTypeSize.isAccessibilitySize ? 113 : 103)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.trainingTypeTitle.uppercased())
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(1.1)
                            .foregroundStyle(bronze)
                            .lineLimit(1)
                        Text(entry.title)
                            .font(.system(size: 19, weight: .semibold, design: .serif))
                            .foregroundStyle(ink)
                            .lineLimit(2)
                        Text(entry.summary)
                            .font(.caption)
                            .foregroundStyle(muted)
                            .lineLimit(2)
                        HStack(spacing: 9) {
                            Label(tr("\(entry.durationWeeks) weeks",
                                     "\(entry.durationWeeks) uker"),
                                  systemImage: "calendar")
                            Label(tr("\(entry.sessionsPerWeek) / week",
                                     "\(entry.sessionsPerWeek) / uke"),
                                  systemImage: "repeat")
                            if !dynamicTypeSize.isAccessibilitySize {
                                Text(localizedLevel(entry.level))
                                    .lineLimit(1)
                            }
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    }
                    .padding(.trailing, 24)
                    Spacer(minLength: 0)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.92),
                            in: RoundedRectangle(cornerRadius: 19))
                .overlay {
                    RoundedRectangle(cornerRadius: 19)
                        .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.55),
                                      lineWidth: 0.7)
                        .allowsHitTesting(false)
                }
                .contentShape(RoundedRectangle(cornerRadius: 19))
            }
            .buttonStyle(.plain)

            LibraryFavoriteButton(
                kind: .plan,
                itemID: entry.id.uuidString,
                title: entry.title,
                subtitle: "\(entry.durationWeeks) weeks · \(entry.level)",
                icon: "calendar.badge.clock"
            )
            .padding(8)
        }
    }
}

// A reusable light glass surface for catalog details and plan setup.
// The material adapts to system appearance without an opaque white slab.
private struct ATHLTHPlanGhostCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(.white.opacity(0.70), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.045), radius: 15, y: 6)
    }
}

struct TrainingPlanCatalogDetailView: View {
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var recents: LibraryRecentsStore

    let entry: TrainingPlanCatalogEntry
    var onPlanCreated: (() -> Void)? = nil

    @State private var createEditableCopy = false
    @State private var showingPersonalizePlan = false
    @State private var showAllWeeks = true
    // Weeks and sessions start collapsed. Generate detailed steps only
    // when requested to keep long plans responsive.
    @State private var expandedWeeks: Set<Int> = []
    @State private var expandedSessionKeys: Set<String> = []
    @State private var inspectedPlanStep: WorkoutTemplateBlock?
    @State private var displayedMuscleFocus: [String] = []

    // A 16-week GymCoach/Zoned plan can generate hundreds of source steps.
    // Recalculate focus only for a new plan/library/language revision, not
    // every time a user expands a week, opens a sheet or toggles a favorite.
    private var muscleFocusRevision: String {
        [
            entry.id.uuidString,
            String(entry.catalogVersion),
            String(entry.durationWeeks),
            String(exerciseLibrary.allExercises.count),
            String(exerciseLibrary.customExercises.count),
            String(exerciseLibrary.lastUpdated?.timeIntervalSince1970 ?? 0),
            String(ATHLTHLocalization.isNorwegian)
        ].joined(separator: "|")
    }

    // Use the exact source that scheduling uses, not a generic blueprint:
    // GymCoach rotates its actual strength workouts and Zoned uses its own
    // source weeks. Resolve each distinct exercise only once for the hero.
    private var verifiedMuscleFocus: [String] {
        let library = exerciseLibrary.allExercises
        var sessions: [PlannedSession] = []
        if let coach = ATHLTHGymCoachStrengthLibrary.program(for: entry.slug) {
            for week in 1...max(entry.durationWeeks, 1) {
                sessions += ATHLTHGymCoachStrengthLibrary.sourceWorkouts(
                    for: coach, week: week
                ).map {
                    ATHLTHGymCoachStrengthLibrary.plannedSession(
                        $0, program: coach, week: week
                    )
                }
            }
        } else if let zoned = ATHLTHZonedPlanLibrary.plan(for: entry.slug) {
            for sourceWeek in zoned.weeks {
                sessions += ATHLTHZonedPlanLibrary.orderedRequiredSessions(
                    in: sourceWeek
                ).compactMap {
                    ATHLTHZonedPlanLibrary.plannedSession(
                        $0, week: sourceWeek, sourcePlan: zoned
                    )
                }
            }
        } else {
            sessions = entry.sessionBlueprints.prefix(entry.sessionsPerWeek).map {
                ATHLTHCatalogPlanSessionFactory.session(
                    entry: entry, blueprint: $0, week: 1
                )
            }
        }
        var seen = Set<String>()
        var muscles = Set<String>()
        for session in sessions {
            for block in session.resolvedWorkoutBlocks where block.kind == .exercise {
                let identity = block.exerciseID?.uuidString ??
                    block.exerciseSlug ?? block.title
                guard seen.insert(identity).inserted else { continue }
                if let match = ATHLTHExerciseReferenceResolver.resolve(
                    block, in: library
                ) {
                    muscles.formUnion(match.exercise.primaryMuscles)
                }
            }
        }
        // Use the same athlete-facing names as the exercise library,
        // not raw English muscle labels from the source dataset.
        return Array(Set(muscles.map {
            exerciseLibrary.localizedBodyPartTitle($0)
        })).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                premiumPlanOverview

                if let guidance = entry.readinessGuidance {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(detailAccent)
                            .frame(width: 35, height: 35)
                            .background(detailAccent.opacity(0.08), in: Circle())
                        VStack(alignment: .leading, spacing: 5) {
                            Text(ATHLTHLocalization.choose(
                                english: "Before you begin",
                                norwegian: "Før du starter"
                            ))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            Text(guidance)
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHPlanDesign.selectedSurface.opacity(0.55),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                planPreview

                Button {
                    createEditableCopy = true
                    showingPersonalizePlan = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "square.on.square")
                            .font(.subheadline.weight(.semibold))
                        Text(
                            ATHLTHLocalization.choose(
                                english: "Build a plan using this plan",
                                norwegian: "Lag en plan med denne planen"
                            )
                        )
                        .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .padding(.horizontal, 17)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 53)
                    .background(
                        .regularMaterial,
                        in: RoundedRectangle(
                            cornerRadius: 17,
                            style: .continuous
                        )
                    )
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: 17,
                            style: .continuous
                        )
                        .stroke(.white.opacity(0.75), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            // iPad / Stage Manager: use the whole available detail column.
            // Responsive cards inside the plan still control readability.
            .frame(maxWidth: .infinity)
        }
        .background(
            ATHLTHPlanDesign.warmCanvas
        )
        .safeAreaInset(edge: .bottom) {
            Button {
                createEditableCopy = false
                showingPersonalizePlan = true
            } label: {
                HStack {
                    Text(ATHLTHLocalization.choose(english: "Choose start date and use plan", norwegian: "Velg startdato og bruk planen"))
                        .font(.headline)
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(ATHLTHPlanDesign.ink, in: RoundedRectangle(cornerRadius: 16))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
        }
        .navigationTitle(entry.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: muscleFocusRevision) {
            displayedMuscleFocus = verifiedMuscleFocus
        }
        .onAppear {
            recents.markUsed(
                .plan,
                itemID: entry.id.uuidString,
                title: entry.title,
                subtitle:
                    "\(entry.durationWeeks) weeks · \(entry.level)",
                icon: "calendar.badge.clock"
            )
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                LibraryFavoriteButton(
                    kind: .plan,
                    itemID: entry.id.uuidString,
                    title: entry.title,
                    subtitle:
                        "\(entry.durationWeeks) weeks · \(entry.level)",
                    icon: "calendar.badge.clock"
                )
            }
        }
        .sheet(isPresented: $showingPersonalizePlan) {
            PersonalizeTrainingPlanView(
                entry: entry,
                onPlanCreated: onPlanCreated,
                createEditableCopy: createEditableCopy
            )
        }
        .sheet(item: $inspectedPlanStep) { step in
            if step.kind == .exercise {
                // The plan preview opens the exact same full exercise card as
                // Exercises and workout timelines, not a generic step dialog.
                ATHLTHLinkedExerciseDetailView(block: step)
            } else {
                NavigationStack {
                ScrollView {
                    ATHLTHWorkoutStepDetails(
                        block: ATHLTHWorkoutStructuredDataMigration.normalize(step),
                        displayTitle: step.title,
                        maximumHeartRateBPM: ATHLTHHeartRateZones.resolvedMaximumBPM(
                            configured: session.onboardingProfile?.maximumHeartRateBPM,
                            dateOfBirth: session.onboardingProfile?.dateOfBirth,
                            usesFemaleEstimate: session.onboardingProfile?.healthSex == .female
                        ),
                        suggestion: nil
                    )
                }
                .background(ATHLTHPlanDesign.warmCanvas)
                .navigationTitle(ATHLTHLocalization.choose(
                    english: "Workout step", norwegian: "Øktdel"
                ))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(ATHLTHLocalization.choose(
                            english: "Close", norwegian: "Lukk"
                        )) {
                            inspectedPlanStep = nil
                        }
                    }
                }
                }
            }
        }
    }

    @ViewBuilder
    private var planPreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(
                        english: "FULL PLAN PREVIEW",
                        norwegian: "HELE PLANEN"
                    ))
                        .font(.caption2.weight(.bold))
                        .tracking(1.6)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )

                    Text(ATHLTHLocalization.choose(
                        english: "Week by week",
                        norwegian: "Uke for uke"
                    ))
                        .font(.title3.weight(.semibold))
                }

                Spacer(minLength: 0)
            }

            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(
                    1...max(
                        showAllWeeks
                            ? entry.durationWeeks
                            : min(entry.durationWeeks, 4),
                        1
                    ),
                    id: \.self
                ) { week in
                    previewWeekCard(week)
                }
            }

            if entry.durationWeeks > 4 {
                Button {
                    withAnimation(
                        .easeInOut(duration: 0.20)
                    ) {
                        showAllWeeks.toggle()
                    }
                } label: {
                    HStack {
                        Text(
                            showAllWeeks
                                ? ATHLTHLocalization.choose(
                                    english: "Show fewer weeks",
                                    norwegian: "Vis færre uker"
                                )
                                : ATHLTHLocalization.format(
                                    english: "Show all %d weeks",
                                    norwegian: "Vis alle %d ukene",
                                    entry.durationWeeks
                                )
                        )
                        .font(.subheadline.weight(.semibold))

                        Spacer()

                        Image(
                            systemName:
                                showAllWeeks
                                    ? "chevron.up"
                                    : "chevron.down"
                        )
                        .font(.caption.bold())
                    }
                    .foregroundStyle(
                        ATHLTHTheme.accent
                    )
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(
                        ATHLTHTheme.accentSoft,
                        in: RoundedRectangle(
                            cornerRadius: 14,
                            style: .continuous
                        )
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .athlthPlanCard()
    }

    private func previewWeekCard(_ week: Int) -> some View {
        let zonedWeek = ATHLTHZonedPlanLibrary.plan(for: entry.slug)?
            .weeks.first(where: { $0.weekNumber == week })
        let sessionsCount = zonedWeek.map {
            ATHLTHZonedPlanLibrary.orderedRequiredSessions(in: $0).count
        } ?? entry.sessionsPerWeek
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    if !expandedWeeks.insert(week).inserted {
                        expandedWeeks.remove(week)
                    }
                }
            } label: {
                HStack(spacing: 14) {
                    Text(String(format: "%02d", week))
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(detailAccent)
                        .frame(width: 49, height: 49)
                        .background(detailAccent.opacity(0.085),
                                    in: RoundedRectangle(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 7) {
                            Text(ATHLTHLocalization.format(
                                english: "Week %d", norwegian: "Uke %d", week
                            ))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            Spacer(minLength: 4)
                            Image(systemName: expandedWeeks.contains(week)
                                  ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(detailAccent)
                                .frame(width: 29, height: 29)
                                .background(ATHLTHPlanDesign.selectedSurface,
                                            in: Circle())
                        }

                        HStack(spacing: 8) {
                            Label(ATHLTHLocalization.format(
                                english: "%d sessions", norwegian: "%d økter",
                                sessionsCount
                            ), systemImage: "calendar")
                            if let km = zonedWeek?.targetKm {
                                Text("·")
                                Text("\(km.formatted()) km")
                            }
                            if let load = zonedWeek?.weeklyLoadScore {
                                Text("·")
                                Text(ATHLTHLocalization.choose(
                                    english: "Load", norwegian: "Belastning"
                                ) + " " + load.formatted())
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                        if let zonedWeek {
                            weekPhaseLabel(zonedWeek.isRecoveryWeek
                                ? ATHLTHLocalization.choose(english: "RECOVERY", norwegian: "RESTITUSJON")
                                : zonedWeek.phase.uppercased())
                        } else if entry.usesCompetitionTaper &&
                                  week >= max(entry.durationWeeks - 1, 1) {
                            weekPhaseLabel(ATHLTHLocalization.choose(
                                english: "TAPER", norwegian: "NEDTRAPPING"
                            ))
                        } else if week.isMultiple(of: 4) && week < entry.durationWeeks {
                            weekPhaseLabel(ATHLTHLocalization.choose(
                                english: "RECOVERY WEEK", norwegian: "ROLIG UKE"
                            ))
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-plan-week-\(week)")
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Show or hide this week's workouts",
                norwegian: "Vis eller skjul ukens treningsøkter"
            ))

            if expandedWeeks.contains(week) {
                Rectangle()
                    .fill(ATHLTHPlanDesign.warmDivider)
                    .frame(height: 1)
                    .padding(.horizontal, 16)
                VStack(alignment: .leading, spacing: 12) {
            if let zonedWeek,
               let zonedPlan = ATHLTHZonedPlanLibrary.plan(for: entry.slug) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 125), spacing: 8)],
                    alignment: .leading,
                    spacing: 8
                ) {
                    if let km = zonedWeek.targetKm {
                        planTargetCell(
                            ATHLTHLocalization.choose(english: "Weekly km", norwegian: "Ukesdistanse"),
                            "\(km.formatted()) km"
                        )
                    }
                    if let km = zonedWeek.targetLongRunKm {
                        planTargetCell(
                            ATHLTHLocalization.choose(english: "Long run", norwegian: "Langtur"),
                            "\(km.formatted()) km"
                        )
                    }
                    if let load = zonedWeek.weeklyLoadScore {
                        planTargetCell(
                            ATHLTHLocalization.choose(english: "Load", norwegian: "Belastning"),
                            load.formatted()
                        )
                    }
                    if let volume = zonedWeek.volumePercent {
                        planTargetCell(
                            ATHLTHLocalization.choose(english: "Volume", norwegian: "Volum"),
                            "\(volume.formatted()) %"
                        )
                    }
                }

                ForEach(
                    Array(ATHLTHZonedPlanLibrary.orderedRequiredSessions(in: zonedWeek).enumerated()),
                    id: \.offset
                ) { index, source in
                    if let workout = ATHLTHZonedPlanLibrary.plannedSession(
                        source, week: zonedWeek, sourcePlan: zonedPlan
                    ) {
                        previewDetailedSessionRow(workout, week: week, index: index)
                    }
                }
                Text(ATHLTHLocalization.choose(
                    english: "Original Zoned heart-rate zones and percentages are shown for each step. Pace examples require individual calibration.",
                    norwegian: "Originale pulssoner og prosent av makspuls fra Zoned vises for hver del. Tempoeksempler må tilpasses individuelt."
                ))
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else if let gymcoach = ATHLTHGymCoachStrengthLibrary.program(for: entry.slug) {
                Text(ATHLTHLocalization.choose(
                    english: "Real GymCoach working sets, reps, RIR and rest periods. This is a repeatable source template; percentage-based loading and future progress must be reviewed and personalized before use.",
                    norwegian: "GymCoach-malens arbeidssett, repetisjoner, RIR og pauser. Prosentbaserte vekter og videre progresjon må tilpasses og godkjennes før bruk."
                ))
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                ForEach(
                    Array(ATHLTHGymCoachStrengthLibrary.sourceWorkouts(
                        for: gymcoach, week: week
                    ).enumerated()),
                    id: \.offset
                ) { index, source in
                    previewDetailedSessionRow(
                        ATHLTHGymCoachStrengthLibrary.plannedSession(
                            source, program: gymcoach, week: week
                        ), week: week, index: index
                    )
                }
            } else {
                ForEach(
                    Array(entry.sessionBlueprints
                        .prefix(entry.sessionsPerWeek).enumerated()),
                    id: \.offset
                ) { index, blueprint in
                    previewWeekSessionRow(blueprint, week: week, index: index)
                }
            }
                }
                .padding(.horizontal, 15)
                .padding(.bottom, 16)
            }
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    expandedWeeks.contains(week)
                        ? detailAccent.opacity(0.28)
                        : ATHLTHPlanDesign.warmDivider.opacity(0.75),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.028), radius: 12, y: 4)
    }

    private func weekPhaseLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
    }

    // Split the session header and its blocks from the week view. The old
    // nested result-builder was too complex for Xcode to type-check and
    // prevented iOS builds even before the Quick Train redesign.
    private func previewWeekSessionRow(
        _ blueprint: TrainingPlanCatalogSessionBlueprint,
        week: Int,
        index: Int
    ) -> some View {
        let workout = ATHLTHCatalogPlanSessionFactory.session(
            entry: entry, blueprint: blueprint, week: week
        )
        return previewDetailedSessionRow(workout, week: week, index: index)
    }

    private func previewDetailedSessionRow(
        _ workout: PlannedSession,
        week: Int,
        index: Int
    ) -> some View {
        let key = "\(week):\(index)"
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    if !expandedSessionKeys.insert(key).inserted {
                        expandedSessionKeys.remove(key)
                    }
                }
            } label: {
                previewSessionHeading(workout, isExpanded: expandedSessionKeys.contains(key))
            }
            .buttonStyle(.plain)
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Show or hide the programmed workout steps",
                norwegian: "Vis eller skjul øvelsene i økten"
            ))

            if expandedSessionKeys.contains(key) {
                previewSessionSteps(workout)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        .background(ATHLTHPlanDesign.warmSurface,
                    in: RoundedRectangle(cornerRadius: 14))
    }

    private func previewSessionHeading(
        _ workout: PlannedSession,
        isExpanded: Bool
    ) -> some View {
        HStack(spacing: 10) {
            Image(ATHLTHPlanWorkoutArtwork.asset(for: workout))
                .resizable()
                .scaledToFill()
                .frame(width: 65, height: 61)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(ATHLTHPlanWorkoutArtwork.label(for: workout).uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(workout.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(2)
                let steps = workout.resolvedWorkoutBlocks.filter { $0.kind != .note }
                let exerciseCount = steps.filter { $0.kind == .exercise }.count
                HStack(spacing: 5) {
                    if exerciseCount > 0 {
                        Text(ATHLTHLocalization.format(
                            english: "%d exercises", norwegian: "%d øvelser",
                            exerciseCount
                        ))
                    } else if !steps.isEmpty {
                        Text(ATHLTHLocalization.format(
                            english: "%d workout steps", norwegian: "%d øktdeler",
                            steps.count
                        ))
                    }
                    if steps.contains(where: { $0.kind == .rest }) {
                        Text("·")
                        Text(ATHLTHLocalization.choose(
                            english: "Rest included", norwegian: "Med pauser"
                        ))
                    }
                    if steps.isEmpty {
                        Text(ATHLTHLocalization.choose(
                            english: "Tap for details", norwegian: "Trykk for detaljer"
                        ))
                    }
                }
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)
            }
            Spacer(minLength: 5)
            if let minutes = workout.durationMinutes, minutes > 0 {
                Text("\(minutes) min")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(.caption.bold())
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
        }
        .contentShape(Rectangle())
        .padding(11)
    }

    @ViewBuilder
    private func previewSessionSteps(_ workout: PlannedSession) -> some View {
        let blocks = workout.resolvedWorkoutBlocks.filter { $0.kind != .note }
        VStack(alignment: .leading, spacing: 0) {
            if blocks.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "No exercise steps available for this session.",
                    norwegian: "Ingen øvelsessteg er lagt til denne økten."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .padding(12)
            } else {
                ForEach(blocks) { block in
                    previewWorkoutBlock(block)
                }
            }
        }
    }

    private func previewWorkoutBlock(_ block: WorkoutTemplateBlock) -> some View {
        Button {
            inspectedPlanStep = block
        } label: {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: block.kind.systemImage)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 19)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 8) {
                    Text(block.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    previewBlockTargets(block)
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
        }
        .buttonStyle(.plain)
        .accessibilityHint(ATHLTHLocalization.choose(
            english: block.kind == .exercise
                ? "Open the exercise in your library" : "Open workout step details",
            norwegian: block.kind == .exercise
                ? "Åpne øvelsen fra øvelsesbiblioteket" : "Åpne øktdelens mål"
        ))
    }

    @ViewBuilder
    private func previewBlockTargets(_ block: WorkoutTemplateBlock) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 100), spacing: 6)],
            alignment: .leading,
            spacing: 6
        ) {
            if let zone = ATHLTHWorkoutStepTargetSummary.zoneLabel(for: block) {
                planTargetCell(
                    ATHLTHLocalization.choose(english: "HR zone", norwegian: "Pulssone"),
                    zone
                )
            }
            if let seconds = block.durationSeconds, seconds > 0 {
                planTargetCell(
                    ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                    ATHLTHWorkoutStepCopy.duration(seconds)
                )
            }
            if let distance = block.distanceMeters, distance > 0 {
                planTargetCell(
                    ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"),
                    distance >= 1_000
                        ? String(format: "%.2f km", distance / 1_000)
                        : "\(Int(distance.rounded())) m"
                )
            }
            if let reps = block.repetitions, reps > 0 {
                let label = block.targetRepetitionsMaximum.map {
                    $0 > reps ? "\(reps)–\($0)" : "\(reps)"
                } ?? "\(reps)"
                planTargetCell(
                    ATHLTHLocalization.choose(english: "Reps", norwegian: "Reps"),
                    label
                )
            }
            if let sets = block.setCount, sets > 0 {
                planTargetCell(
                    ATHLTHLocalization.choose(english: "Sets", norwegian: "Sett"),
                    "\(sets)"
                )
            }
            if let rest = block.restBetweenSetsSeconds, rest > 0 {
                planTargetCell(
                    ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"),
                    ATHLTHWorkoutStepCopy.duration(rest)
                )
            }
            if let rir = block.targetRepsInReserve {
                planTargetCell("RIR", "\(rir)")
            }
        }
    }

    private func planTargetCell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(
            ATHLTHPlanDesign.selectedSurface.opacity(0.65),
            in: RoundedRectangle(cornerRadius: 9)
        )
    }

    /// One plan identity, not three full-width KPI cards followed by a
    /// second header repeating the same goal and workout type.
    private var premiumPlanOverview: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: entry.trainingTypeIcon)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(detailAccent)
                    .frame(width: 56, height: 56)
                    .background(detailAccent.opacity(0.09),
                                in: RoundedRectangle(cornerRadius: 17, style: .continuous))

                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.trainingTypeTitle.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.8)
                        .foregroundStyle(detailAccent)
                    Text(entry.title)
                        .font(.system(size: 27, weight: .semibold, design: .serif))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            Text(entry.summary)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    premiumPlanChip(entry.goal, icon: "scope")
                    premiumPlanChip(planLevelTitle, icon: "speedometer")
                }
                VStack(alignment: .leading, spacing: 8) {
                    premiumPlanChip(entry.goal, icon: "scope")
                    premiumPlanChip(planLevelTitle, icon: "speedometer")
                }
            }

            if entry.tags.contains("no equipment") {
                Label(ATHLTHLocalization.choose(
                    english: "No equipment needed · bodyweight only",
                    norwegian: "Ingen utstyr nødvendig · kun kroppsvekt"
                ), systemImage: "checkmark.circle")
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }

            Rectangle()
                .fill(ATHLTHPlanDesign.warmDivider)
                .frame(height: 1)

            HStack(alignment: .center, spacing: 0) {
                premiumPlanMetric(
                    String(entry.durationWeeks),
                    label: ATHLTHLocalization.choose(english: "Weeks", norwegian: "Uker")
                )
                premiumMetricSeparator
                premiumPlanMetric(
                    String(entry.sessionsPerWeek),
                    label: ATHLTHLocalization.choose(english: "Sessions / week", norwegian: "Økter / uke")
                )
                premiumMetricSeparator
                premiumPlanMetric(
                    String(entry.durationWeeks * entry.sessionsPerWeek),
                    label: ATHLTHLocalization.choose(english: "Total sessions", norwegian: "Økter totalt")
                )
            }

            if !distinctWorkoutKinds.isEmpty {
                HStack(spacing: 9) {
                    Text(ATHLTHLocalization.choose(
                        english: "WORKOUT TYPES", norwegian: "ØKTTYPER"
                    ))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(distinctWorkoutKinds.enumerated()), id: \.offset) { _, kind in
                                Label(kind.title, systemImage: kind.systemImage)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(detailAccent)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(ATHLTHPlanDesign.selectedSurface,
                                                in: Capsule())
                            }
                        }
                    }
                }
            }

            if !displayedMuscleFocus.isEmpty {
                Rectangle()
                    .fill(ATHLTHPlanDesign.warmDivider)
                    .frame(height: 1)
                VStack(alignment: .leading, spacing: 6) {
                    Text(ATHLTHLocalization.choose(
                        english: "MUSCLE GROUPS IN THE PLAN",
                        norwegian: "MUSKELGRUPPER I PLANEN"
                    ))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.1)
                    .foregroundStyle(detailAccent)
                    Text(displayedMuscleFocus.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(LinearGradient(
                    colors: [.white, Color(red: 0.988, green: 0.977, blue: 0.955)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .strokeBorder(detailAccent.opacity(0.17), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.035), radius: 15, y: 6)
        .accessibilityIdentifier("athlth-premium-plan-overview")
    }

    private var distinctWorkoutKinds: [WorkoutKind] {
        var seen = Set<WorkoutKind>()
        return entry.workoutKinds.filter { seen.insert($0).inserted }
    }

    private var planLevelTitle: String {
        switch entry.level.lowercased() {
        case "beginner", "novice":
            return ATHLTHLocalization.choose(english: "Beginner", norwegian: "Nybegynner")
        case "intermediate":
            return ATHLTHLocalization.choose(english: "Intermediate", norwegian: "Middels")
        case "advanced":
            return ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert")
        case "expert":
            return ATHLTHLocalization.choose(english: "Expert", norwegian: "Erfaren")
        default:
            return entry.level
        }
    }

    private func premiumPlanChip(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.medium))
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .lineLimit(1)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(ATHLTHPlanDesign.selectedSurface.opacity(0.7),
                        in: Capsule())
    }

    private func premiumPlanMetric(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    private var premiumMetricSeparator: some View {
        Rectangle()
            .fill(ATHLTHPlanDesign.warmDivider)
            .frame(width: 1, height: 43)
    }

    private var detailAccent: Color {
        ATHLTHPlanDesign.accentInk
    }

}


struct PersonalizeTrainingPlanView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let entry: TrainingPlanCatalogEntry
    var onPlanCreated: (() -> Void)? = nil
    var createEditableCopy = false

    @State private var startDate = Date()
    @State private var selectedDays: Set<Int> = []
    @State private var configured = false
    @State private var scheduleError: String?
    @State private var existingPlanToOpen: TrainingPlan?

    private let dayLabels = [
        "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"
    ]

    private var hasValidDays: Bool {
        selectedDays.count == entry.sessionsPerWeek
    }

    private var resolvedStartDate: Date {
        AppSessionStore.catalogWeekStart(
            onOrAfter: startDate
        )
    }

    private var endDate: Date {
        Calendar.current.date(
            byAdding: .day,
            value: max(entry.durationWeeks * 7 - 1, 0),
            to: resolvedStartDate
        ) ?? resolvedStartDate
    }

    private var existingScheduledPlan: TrainingPlan? {
        guard !createEditableCopy else { return nil }
        return session.existingScheduledCatalogPlan(
            entry,
            startDate: resolvedStartDate
        )
    }

    private var conflictingPlan: TrainingPlan? {
        guard existingScheduledPlan == nil else {
            return nil
        }

        return session.trainingPlanConflict(
            startDate: resolvedStartDate,
            weekCount: entry.durationWeeks
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    LibraryPremiumIntro(
                        eyebrow: createEditableCopy
                            ? ATHLTHLocalization.choose(
                                english: "BUILD FROM TEMPLATE",
                                norwegian: "BYGG FRA MAL"
                            )
                            : ATHLTHLocalization.choose(
                                english: "MAKE IT MINE",
                                norwegian: "GJØR DEN TIL MIN"
                            ),
                        title: entry.title,
                        subtitle: createEditableCopy
                            ? ATHLTHLocalization.choose(
                                english: "Start with this plan's workouts, choose your days and edit your own version after creating it.",
                                norwegian: "Bruk øktene fra denne planen, velg treningsdager og rediger din egen versjon etter opprettelsen."
                            )
                            : ATHLTHLocalization.choose(
                                english: "Choose when this plan fits your life. ATHLTH keeps its structure and places workouts on your preferred days.",
                                norwegian: "Velg startdato og treningsdager. ATHLTH beholder oppbyggingen og legger øktene på dagene du ønsker."
                            ),
                        icon: "slider.horizontal.3",
                        accent: ATHLTHTheme.accent
                    ) {
                        HStack(spacing: 8) {
                            LibraryStatPill(
                                value: "\(entry.durationWeeks)",
                                label: "weeks",
                                icon: "calendar",
                                tint: ATHLTHTheme.accent
                            )

                            LibraryStatPill(
                                value: "\(entry.sessionsPerWeek)",
                                label: "days / week",
                                icon: "repeat",
                                tint: ATHLTHTheme.vitality
                            )
                        }
                    }

                    ATHLTHPlanGhostCard {
                        VStack(alignment: .leading, spacing: 13) {
                            Text("START")
                                .font(.caption2.weight(.bold))
                                .tracking(1.6)
                                .foregroundStyle(
                                    ATHLTHTheme.mutedText
                                )

                            DatePicker(
                                ATHLTHLocalization.choose(
                                    english: "Preferred start",
                                    norwegian: "Ønsket start"
                                ),
                                selection: $startDate,
                                in: Calendar.current.startOfDay(
                                    for: Date()
                                )...,
                                displayedComponents: .date
                            )

                            Divider()

                            HStack {
                                Text(ATHLTHLocalization.choose(
                                    english: "Plan begins", norwegian: "Planen starter"
                                ))
                                    .font(.subheadline)
                                    .foregroundStyle(
                                        ATHLTHTheme.mutedText
                                    )

                                Spacer()

                                Text(
                                    resolvedStartDate.formatted(
                                        date: .abbreviated,
                                        time: .omitted
                                    )
                                )
                                .font(.subheadline.weight(.semibold))
                            }

                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Library plans run Monday–Sunday. ATHLTH starts this plan on the first Monday on or after your preferred date.",
                                    norwegian: "Bibliotekplaner går fra mandag til søndag. Planen starter første mandag på eller etter ønsket dato."
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)

                            Divider()

                            HStack {
                                Text(ATHLTHLocalization.choose(
                                        english: "Estimated finish", norwegian: "Forventet sluttdato"
                                    ))
                                    .font(.subheadline)
                                    .foregroundStyle(
                                        ATHLTHTheme.mutedText
                                    )

                                Spacer()

                                Text(
                                    endDate.formatted(
                                        date: .abbreviated,
                                        time: .omitted
                                    )
                                )
                                .font(.subheadline.weight(.semibold))
                            }
                        }
                    }

                    ATHLTHPlanGhostCard {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ATHLTHLocalization.choose(
                                        english: "TRAINING DAYS", norwegian: "TRENINGSDAGER"
                                    ))
                                        .font(
                                            .system(
                                                size: 9,
                                                weight: .bold
                                            )
                                        )
                                        .tracking(1.6)
                                        .foregroundStyle(
                                            ATHLTHTheme.mutedText
                                        )

                                    Text(
                                        "Choose \(entry.sessionsPerWeek) days"
                                    )
                                    .font(.headline)
                                }

                                Spacer()

                                Text(
                                    "\(selectedDays.count)/\(entry.sessionsPerWeek)"
                                )
                                .font(.caption.weight(.bold))
                                .foregroundStyle(
                                    hasValidDays
                                        ? ATHLTHTheme.vitality
                                        : ATHLTHTheme.accent
                                )
                            }

                            HStack(spacing: 7) {
                                ForEach(1...7, id: \.self) { day in
                                    let selected =
                                        selectedDays.contains(day)

                                    Button {
                                        toggleDay(day)
                                    } label: {
                                        Text(dayLabels[day - 1])
                                            .font(
                                                .system(
                                                    size: 11,
                                                    weight: .bold
                                                )
                                            )
                                            .foregroundStyle(
                                                selected
                                                    ? Color.white
                                                    : ATHLTHTheme
                                                        .primaryText
                                                        .opacity(0.72)
                                            )
                                            .frame(
                                                maxWidth: .infinity
                                            )
                                            .frame(height: 42)
                                            .background(
                                                selected
                                                    ? ATHLTHTheme.accent
                                                    : Color.white
                                                        .opacity(0.70),
                                                in: RoundedRectangle(
                                                    cornerRadius: 12,
                                                    style: .continuous
                                                )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Text(
                                "The plan keeps its workout order. ATHLTH maps session 1, 2, 3 and so on to your selected days each week."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }

                    ATHLTHPlanGhostCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(ATHLTHLocalization.choose(
                        english: "PLAN FIT", norwegian: "PLANPASSFORM"
                    ))
                                .font(.caption2.weight(.bold))
                                .tracking(1.6)
                                .foregroundStyle(
                                    ATHLTHTheme.mutedText
                                )

                            Label(
                                entry.level,
                                systemImage: "speedometer"
                            )
                            .font(.subheadline.weight(.semibold))

                            Label(
                                entry.goal,
                                systemImage: "scope"
                            )
                            .font(.subheadline.weight(.semibold))

                            Text(
                                "You can still edit individual workouts, exercises, routes and targets after the plan is created."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }

                    if let existing =
                        existingScheduledPlan {
                        HStack(
                            alignment: .top,
                            spacing: 11
                        ) {
                            Image(
                                systemName:
                                    "checkmark.circle.fill"
                            )
                            .foregroundStyle(
                                ATHLTHTheme.vitality
                            )

                            VStack(
                                alignment: .leading,
                                spacing: 3
                            ) {
                                Text(
                                    "Plan already scheduled"
                                )
                                .font(
                                    .subheadline
                                        .weight(
                                            .semibold
                                        )
                                )

                                Text(
                                    "\(existing.title) starts \((existing.startDate ?? resolvedStartDate).formatted(date: .abbreviated, time: .omitted)). Open it instead of creating a duplicate."
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    .secondary
                                )
                            }
                        }
                        .padding(14)
                        .background(
                            ATHLTHTheme
                                .vitalitySoft
                                .opacity(0.58),
                            in:
                                RoundedRectangle(
                                    cornerRadius: 16,
                                    style: .continuous
                                )
                        )
                    } else if let conflict =
                                conflictingPlan {
                        HStack(alignment: .top, spacing: 11) {
                            Image(
                                systemName:
                                    "calendar.badge.exclamationmark"
                            )
                            .foregroundStyle(Color.orange)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(ATHLTHLocalization.choose(
                                    english: "This overlaps another plan",
                                    norwegian: "Perioden overlapper en annen plan"
                                ))
                                    .font(.subheadline.weight(.semibold))

                                Text(
                                    ATHLTHLocalization.choose(
                                        english: "\(conflict.title) already covers part of these dates. Choose another start date.",
                                        norwegian: "\(conflict.title) dekker allerede deler av perioden. Velg en annen startdato."
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(14)
                        .background(
                            Color.orange.opacity(0.08),
                            in: RoundedRectangle(
                                cornerRadius: 16,
                                style: .continuous
                            )
                        )
                    }

                    Button {
                        if let existing =
                            existingScheduledPlan {
                            existingPlanToOpen =
                                existing
                        } else {
                            createScheduledPlan()
                        }
                    } label: {
                        HStack {
                            Label(
                                createEditableCopy
                                    ? ATHLTHLocalization.choose(
                                        english: "Build my version",
                                        norwegian: "Bygg min versjon"
                                    )
                                    : existingScheduledPlan == nil
                                        ? ATHLTHLocalization.choose(
                                            english: "Create my plan",
                                            norwegian: "Opprett min plan"
                                        )
                                        : ATHLTHLocalization.choose(
                                            english: "Open existing plan",
                                            norwegian: "Åpne eksisterende plan"
                                        ),
                                systemImage:
                                    existingScheduledPlan == nil
                                        ? "calendar.badge.plus"
                                        : "calendar"
                            )
                            .font(.headline)

                            Spacer()

                            Image(systemName: "arrow.right")
                                .font(.caption.bold())
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 17)
                        .frame(height: 54)
                        .background(
                            existingScheduledPlan == nil
                                ? ATHLTHTheme.accentDeep
                                : ATHLTHTheme.vitality,
                            in: RoundedRectangle(
                                cornerRadius: 16,
                                style: .continuous
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(
                        !hasValidDays ||
                        (
                            conflictingPlan != nil &&
                            existingScheduledPlan == nil
                        )
                    )
                    .opacity(
                        !hasValidDays ||
                        (
                            conflictingPlan != nil &&
                            existingScheduledPlan == nil
                        )
                            ? 0.45
                            : 1
                    )

                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(
                ATHLTHPremiumCanvas(
                    accent: ATHLTHTheme.accent.opacity(0.24)
                )
            )
            .navigationTitle(
                createEditableCopy
                    ? ATHLTHLocalization.choose(
                        english: "Build from this plan",
                        norwegian: "Bygg fra denne planen"
                    )
                    : ATHLTHLocalization.choose(
                        english: "Make it mine",
                        norwegian: "Gjør den til min"
                    )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Close",
                        norwegian: "Lukk"
                    )) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                guard !configured else { return }
                configured = true
                startDate =
                    session.suggestedTrainingPlanStartDate
                selectedDays = Set(
                    defaultDays(
                        for: entry.sessionsPerWeek
                    )
                )
            }
            .sheet(
                item: $existingPlanToOpen
            ) { plan in
                NavigationStack {
                    ScrollView {
                        AdvancedPlannerView(
                            planID: plan.id
                        )
                        .padding()
                    }
                    .background(
                        ATHLTHPremiumCanvas(
                            accent:
                                ATHLTHTheme
                                    .accent
                                    .opacity(0.35)
                        )
                    )
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                                existingPlanToOpen = nil
                            }
                        }
                    }
                    .navigationTitle(plan.title)
                    .navigationBarTitleDisplayMode(
                        .inline
                    )
                }
            }
            .alert(
                "Could not create plan",
                isPresented: Binding(
                    get: { scheduleError != nil },
                    set: { shown in
                        if !shown {
                            scheduleError = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(scheduleError ?? "")
            }
        }
    }

    private func toggleDay(
        _ day: Int
    ) {
        if selectedDays.contains(day) {
            selectedDays.remove(day)
            return
        }

        guard selectedDays.count < entry.sessionsPerWeek
        else {
            return
        }

        selectedDays.insert(day)
    }

    private func defaultDays(
        for count: Int
    ) -> [Int] {
        TrainingPlanCatalogEntry.defaultDayIndexes(for: count)
    }

    private func createScheduledPlan() {
        guard hasValidDays, conflictingPlan == nil else { return }
        guard entry.hasCompleteWorkoutPattern else {
            scheduleError = ATHLTHLocalization.choose(
                english: "This plan contains an unsupported workout type. No sessions were created.",
                norwegian: "Planen inneholder en øktype som ikke støttes. Ingen økter ble opprettet."
            )
            return
        }

        let plan: TrainingPlan?
        if createEditableCopy {
            // A separate plan is scheduled from a private reusable copy.
            // The curated catalog entry itself is never mutated.
            if let template = session.saveCatalogPlanTemplate(
                entry,
                preferredDayIndexes: selectedDays.sorted(),
                exerciseLibrary: exerciseLibrary.allExercises
            ) {
                let created = session.usePlanTemplate(
                    template.id,
                    startDate: resolvedStartDate
                )
                if created == nil {
                    // Do not leave a stray template if scheduling failed.
                    session.deletePlanTemplate(template.id)
                }
                plan = created
            } else {
                plan = nil
            }
        } else {
            plan = session.scheduleCatalogPlan(
                entry,
                startDate: resolvedStartDate,
                preferredDayIndexes: selectedDays.sorted(),
                exerciseLibrary: exerciseLibrary.allExercises
            )
        }

        guard let plan else {
            scheduleError = ATHLTHLocalization.choose(
                english: "The plan could not be saved. Check that its exercises exist in your library and try again. No new plan was created.",
                norwegian: "Planen kunne ikke lagres. Kontroller at øvelsene finnes i biblioteket, og prøv igjen. Ingen ny plan ble opprettet."
            )
            return
        }

        existingPlanToOpen = plan
        onPlanCreated?()
    }
}

/// Resolve explicit saved-source links in one pass over template tags,
/// without comparing every template with every scheduled plan.
enum ATHLTHPersonalPlanLinks {
    static func projection(
        scheduledIDs: Set<UUID>,
        templates: [(id: UUID, tags: [String])],
        favoriteIDs: Set<String>
    ) -> (hiddenCopyIDs: Set<UUID>, matchedFavorites: Set<String>) {
        let sources = Dictionary(uniqueKeysWithValues: scheduledIDs.map {
            ("saved-source:" + $0.uuidString, $0.uuidString)
        })
        var hidden = Set<UUID>()
        var matched = favoriteIDs
        for template in templates {
            let isFavorite = favoriteIDs.contains(template.id.uuidString)
            for tag in template.tags {
                guard let source = sources[tag] else { continue }
                hidden.insert(template.id)
                if isFavorite { matched.insert(source) }
            }
        }
        return (hidden, matched)
    }
}

struct MyTrainingPlansLibraryView: View {
    @EnvironmentObject private var social: SocialStore
    var onOpenPlan: ((UUID) -> Void)? = nil
    var onCreatePlan: (() -> Void)? = nil
    var showsFavoritesFilter = true
    @Environment(\.athlthLibraryInspect) private var inspect

    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var goalStore: GoalStore

    @State private var showingCreatePlan = false
    @State private var scheduleError: String?
    @State private var reviewingPlan: TrainingPlan?
    @State private var editingScheduledPlan: TrainingPlan?
    @State private var editLaunchID = UUID()
    @State private var pendingPlanAction: PersonalPlanAction?
    @State private var preparedShare: MessageShareDraft?
    @State private var shareError: String?
    @State private var libraryWidth: CGFloat = 390
    @State private var displayMode: ATHLTHLibraryDisplayMode = .list
    @State private var preferredColumns = 0
    @State private var query = ""
    @State private var searchExpanded = false
    @State private var favoritesOnly = false
    @State private var visibleLimit = ATHLTHLibraryPagination.pageSize
    @State private var visibleStartIndex = 0
    @State private var alphabetJumpRevision = 0

    private struct PersonalPlanAction: Identifiable {
        enum Kind { case deactivate, deleteScheduled, deleteTemplate }
        let plan: TrainingPlan
        let kind: Kind
        var id: UUID { plan.id }
    }

    private var normalizedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Filter each source once; sort only the combined collection below.
    // Sorting each source and then sorting their union did redundant work.
    private func matchesPlan(
        _ plan: TrainingPlan, favoriteIDs: Set<String>
    ) -> Bool {
        !social.isMarketplaceCreatorBlocked(plan.sharedSourceOwnerID) &&
        (normalizedQuery.isEmpty ||
         plan.title.localizedStandardContains(normalizedQuery)) &&
        (!showsFavoritesFilter || !favoritesOnly || favoriteIDs.contains(plan.id.uuidString))
    }

    private var cardColumns: [GridItem] {
        ATHLTHLibraryResponsiveLayout.columns(
            mode: displayMode,
            width: libraryWidth,
            reservedHorizontalSpace: 36,
            preferredColumns: preferredColumns
        )
    }

    var body: some View {
        let favoriteIDs: Set<String> = showsFavoritesFilter && favoritesOnly
            ? Set(favorites.favorites.lazy
                .filter { $0.itemType == .plan }
                .map(\.itemID))
            : []
        let allScheduled = session.trainingPlans
        let scheduledIDs = Set(allScheduled.map(\.id))
        // A saved-source marker is the only reliable identity link. Never
        // collapse unrelated plans merely because they share a title.
        let links = ATHLTHPersonalPlanLinks.projection(
            scheduledIDs: scheduledIDs,
            templates: session.planTemplates.map { (id: $0.id, tags: $0.tags) },
            favoriteIDs: favoriteIDs
        )
        let hiddenCopyIDs = links.hiddenCopyIDs
        let matchedFavorites = links.matchedFavorites
        let templates = session.planTemplates.filter {
            !hiddenCopyIDs.contains($0.id) && matchesPlan($0, favoriteIDs: matchedFavorites)
        }
        let scheduled = allScheduled.filter { matchesPlan($0, favoriteIDs: matchedFavorites) }
        let active = scheduled.first {
            $0.id == session.activePlan?.id &&
                !session.isTrainingPlanPaused($0.id) && !session.isTrainingPlanDeactivated($0.id)
        }
        let upcoming = scheduled.filter {
            $0.id != active?.id && session.trainingPlanStatus($0) == .upcoming &&
                !session.isTrainingPlanPaused($0.id) && !session.isTrainingPlanDeactivated($0.id)
        }.sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }
        let featuredIDs = Set(upcoming.map(\.id) + (active.map { [$0.id] } ?? []))
        let remainingScheduled = scheduled.filter { !featuredIDs.contains($0.id) }
        let plans = ATHLTHLibraryAlphabetSort.sorted(
            templates + remainingScheduled
        ) { $0.title }
        let visiblePlans = ATHLTHLibraryAlphabetWindow.visible(
            plans, start: visibleStartIndex, limit: visibleLimit
        )
        let templateIDs = Set(templates.map(\.id))
        let alphabet = ATHLTHLibraryAlphabetLookup(
            items: plans, id: { $0.id }, title: { $0.title }
        )
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 10) {
                    Text(ATHLTHLocalization.choose(
                        english: "\(templates.count + scheduled.count) plans",
                        norwegian: "\(templates.count + scheduled.count) planer"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    Spacer(minLength: 4)
                    Button { searchExpanded.toggle() } label: {
                        Image(systemName: "magnifyingglass")
                            .frame(width: 38, height: 38)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Search plans", norwegian: "Søk i planer"
                    ))
                    ATHLTHLibraryDisplayPicker(
                        selection: $displayMode,
                        columns: $preferredColumns
                    )
                }
                if showsFavoritesFilter {
                HStack(spacing: 8) {
                    Button { favoritesOnly.toggle() } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Favorites", norwegian: "Favoritter"
                        ), systemImage: favoritesOnly ? "star.fill" : "star")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 38)
                            .background(
                                ATHLTHPlanDesign.selectedSurface, in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(favoritesOnly ? [.isSelected] : [])
                    Spacer(minLength: 0)
                }
                }
                if searchExpanded || !query.isEmpty {
                    ATHLTHLibrarySearchField(
                        text: $query,
                        englishPlaceholder: "Search my plans",
                        norwegianPlaceholder: "Søk i mine planer"
                    )
                }

                if active != nil || !upcoming.isEmpty {
                    featuredPlans(active: active, upcoming: upcoming)
                }

                if !plans.isEmpty {
                    planSectionHeader(
                        ATHLTHLocalization.choose(english: "My plans", norwegian: "Mine planer"),
                        detail: ATHLTHLocalization.choose(
                            english: "Saved, paused and previous training plans.",
                            norwegian: "Lagrede, pauset og tidligere treningsplaner."
                        )
                    )
                    LazyVGrid(columns: cardColumns, spacing: 12) {
                        ForEach(visiblePlans) { plan in
                            Group {
                            if templateIDs.contains(plan.id) {
                                if displayMode == .grid {
                                    compactPersonalPlanTile(plan, reusable: true)
                                } else {
                                    templateCard(plan)
                                }
                            } else {
                                if displayMode == .grid {
                                    compactPersonalPlanTile(plan, reusable: false)
                                } else {
                                    featuredPlanTile(plan, active: false)
                                }
                            }
                            }
                            .onAppear {
                                let end = min(plans.count, visibleStartIndex + visibleLimit)
                                let start = max(visibleStartIndex, end - 12)
                                guard start >= 0, start < end, end < plans.count,
                                      plans[start..<end].contains(where: { $0.id == plan.id }) else { return }
                                visibleLimit += ATHLTHLibraryPagination.pageSize
                            }
                        }
                    }
                    ATHLTHLibraryLoadMoreButton(
                        shown: visiblePlans.count,
                        total: ATHLTHLibraryAlphabetWindow.remaining(
                            total: plans.count, start: visibleStartIndex
                        )
                    ) {
                        visibleLimit += ATHLTHLibraryPagination.pageSize
                    }
                }

                if templates.isEmpty && scheduled.isEmpty {
                    ContentUnavailableView {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "No plans yet", norwegian: "Ingen planer ennå"
                            ),
                            systemImage: "calendar.badge.plus"
                        )
                    } description: {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "Save a plan from Plan Library or create one from scratch.",
                                norwegian: "Lagre en plan fra biblioteket, eller opprett en ny."
                            )
                        )
                    } actions: {
                        Button(ATHLTHLocalization.choose(
                            english: "Create Plan", norwegian: "Opprett plan"
                        )) {
                            if let onCreatePlan { onCreatePlan() }
                            else { showingCreatePlan = true }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTheme.accent)
                    }
                    .padding(.top, 36)
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, plans.count > ATHLTHLibraryPagination.pageSize && !alphabet.targets.isEmpty ? 42 : 18)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
        }
        .id(alphabetJumpRevision)
        .overlay(alignment: .trailing) {
            if plans.count > ATHLTHLibraryPagination.pageSize && !alphabet.targets.isEmpty {
                ATHLTHExerciseAlphabetIndex(targets: alphabet.targets) { target in
                    guard let index = alphabet.index(for: target) else { return }
                    visibleStartIndex = index
                    visibleLimit = ATHLTHLibraryPagination.pageSize
                    alphabetJumpRevision += 1
                }
                .padding(.trailing, 6)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) {
            libraryWidth = $0
        }
        .onChange(of: query) { _, _ in
            // The text field must retain identity and keyboard focus while
            // the My Plans result set changes on every typed character.
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onChange(of: favoritesOnly) { _, _ in
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onAppear {
            displayMode = .load(userID: session.profile.userID)
            preferredColumns = ATHLTHLibraryColumnPreference.load(
                userID: session.profile.userID
            )
        }
        .onChange(of: session.profile.userID) { _, userID in
            displayMode = .load(userID: userID)
            preferredColumns = ATHLTHLibraryColumnPreference.load(userID: userID)
        }
        .onChange(of: displayMode) { _, mode in
            mode.save(userID: session.profile.userID)
        }
        .onChange(of: preferredColumns) { _, count in
            ATHLTHLibraryColumnPreference.save(count, userID: session.profile.userID)
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top < -28
        } action: { _, isPulling in
            if isPulling { searchExpanded = true }
        }
        .task { await favorites.refresh() }
        .background(
            ATHLTHPremiumCanvas(
                accent: ATHLTHTheme.accent.opacity(0.26)
            )
        )
        .navigationTitle(ATHLTHLocalization.choose(
            english: "My Plans", norwegian: "Mine planer"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if let onCreatePlan { onCreatePlan() }
                    else { showingCreatePlan = true }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Create training plan", norwegian: "Opprett treningsplan"
                ))
            }
        }
        .sheet(isPresented: $showingCreatePlan) {
            TrainingPlanCreationView()
        }
        .sheet(item: $editingScheduledPlan) { plan in
            ATHLTHTrainingPlanBuilderFlow(
                startsAtSourceChoice: false,
                initialAdvanced: plan.builderProfile?.mode != .basic,
                draftID: editLaunchID,
                editingPlan: plan,
                editingReusablePlan: session.planTemplates.contains(where: { $0.id == plan.id })
            )
        }
        .confirmationDialog(
            pendingPlanAction?.plan.title ?? "",
            isPresented: Binding(
                get: { pendingPlanAction != nil },
                set: { if !$0 { pendingPlanAction = nil } }
            ), titleVisibility: .visible, presenting: pendingPlanAction
        ) { action in
            Button(action.kind == .deactivate
                   ? ATHLTHLocalization.choose(english: "Deactivate plan", norwegian: "Deaktiver plan")
                   : ATHLTHLocalization.choose(english: "Delete plan", norwegian: "Slett plan"),
                   role: .destructive) {
                performPlanAction(action)
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: { action in
            switch action.kind {
            case .deactivate:
                Text(ATHLTHLocalization.choose(english: "The plan is kept in My Plans and can be reactivated later.", norwegian: "Planen beholdes i Mine planer og kan aktiveres på nytt senere."))
            case .deleteScheduled:
                Text(ATHLTHLocalization.choose(english: "The plan, its remaining schedule and its linked saved copy are removed. Recorded workout history is kept.", norwegian: "Planen, resterende planlegging og den tilknyttede lagrede kopien fjernes. Registrert treningshistorikk beholdes."))
            case .deleteTemplate:
                Text(ATHLTHLocalization.choose(english: "The saved plan is removed from My Plans.", norwegian: "Den lagrede planen fjernes fra Mine planer."))
            }
        }
        .sheet(item: $preparedShare) { draft in
            ATHLTHDirectShareSheet(draft: draft)
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Could not share plan", norwegian: "Kunne ikke dele planen"
            ),
            isPresented: Binding(
                get: { shareError != nil },
                set: { if !$0 { shareError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shareError ?? "")
        }
        .sheet(item: $reviewingPlan) { plan in
            MissedWorkoutsReviewView(
                planID: plan.id
            )
        }
        .alert(
            ATHLTHLocalization.choose(english: "Could not update plan", norwegian: "Kunne ikke oppdatere planen"),
            isPresented: Binding(
                get: { scheduleError != nil },
                set: { shown in
                    if !shown { scheduleError = nil }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(scheduleError ?? "")
        }
    }

    private func performPlanAction(_ action: PersonalPlanAction) {
        switch action.kind {
        case .deactivate:
            if !session.deactivateTrainingPlan(action.plan.id) {
                scheduleError = ATHLTHLocalization.choose(english: "Could not deactivate the plan.", norwegian: "Kunne ikke deaktivere planen.")
            }
        case .deleteScheduled:
            let linkedIDs = session.planTemplates.filter {
                $0.tags.contains("saved-source:" + action.plan.id.uuidString)
            }.map(\.id)
            goalStore.setLinkedPlan(action.plan.id, goalIDs: [])
            session.deleteTrainingPlan(action.plan.id)
            for id in linkedIDs { session.deletePlanTemplate(id) }
        case .deleteTemplate:
            session.deletePlanTemplate(action.plan.id)
        }
        pendingPlanAction = nil
        visibleStartIndex = 0
        visibleLimit = ATHLTHLibraryPagination.pageSize
    }

    private func editPlanAction(_ plan: TrainingPlan) -> some View {
        Button {
            editLaunchID = UUID()
            editingScheduledPlan = plan
        } label: {
            Label(ATHLTHLocalization.choose(english: "Edit plan", norwegian: "Rediger plan"), systemImage: "pencil")
        }
    }

    @ViewBuilder
    private func scheduledPlanManagementActions(_ plan: TrainingPlan) -> some View {
        editPlanAction(plan)
        if session.isTrainingPlanPaused(plan.id) || session.isTrainingPlanDeactivated(plan.id) {
            Button {
                if !session.resumeTrainingPlan(plan.id) {
                    scheduleError = ATHLTHLocalization.choose(english: "The plan overlaps another scheduled plan. Adjust its dates before reactivating.", norwegian: "Planen overlapper en annen plan. Endre datoene før du aktiverer den på nytt.")
                }
            } label: {
                Label(ATHLTHLocalization.choose(english: "Reactivate plan", norwegian: "Aktiver plan"), systemImage: "play.circle")
            }
        } else if session.trainingPlanStatus(plan) != .completed {
            Button {
                pendingPlanAction = PersonalPlanAction(plan: plan, kind: .deactivate)
            } label: {
                Label(ATHLTHLocalization.choose(english: "Deactivate plan", norwegian: "Deaktiver plan"), systemImage: "pause.circle")
            }
        }
    }

    private func deletePlanAction(_ plan: TrainingPlan, reusable: Bool) -> some View {
        Button(role: .destructive) {
            pendingPlanAction = PersonalPlanAction(plan: plan, kind: reusable ? .deleteTemplate : .deleteScheduled)
        } label: {
            Label(ATHLTHLocalization.choose(english: "Delete plan", norwegian: "Slett plan"), systemImage: "trash")
        }
    }

    private func featuredPlans(active: TrainingPlan?, upcoming: [TrainingPlan]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if libraryWidth >= 700, active != nil, !upcoming.isEmpty {
                HStack(alignment: .top, spacing: 16) {
                    activePlanSection(active)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    upcomingPlanSection(upcoming)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                if active != nil { activePlanSection(active) }
                if !upcoming.isEmpty { upcomingPlanSection(upcoming) }
            }
        }
    }

    private func activePlanSection(_ plan: TrainingPlan?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ATHLTHLocalization.choose(english: "Active plan", norwegian: "Aktiv plan"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            if let plan {
                featuredPlanTile(plan, active: true)
            }
        }
    }

    private func upcomingPlanSection(_ plans: [TrainingPlan]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ATHLTHLocalization.choose(english: "Upcoming plans", norwegian: "Kommende planer"))
                .font(.headline)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            ForEach(plans) { plan in
                featuredPlanTile(plan, active: false)
            }
        }
    }

    private func linkedTemplate(for plan: TrainingPlan) -> TrainingPlan? {
        session.planTemplates.first { $0.tags.contains("saved-source:" + plan.id.uuidString) }
    }

    private func favoritePlanID(_ plan: TrainingPlan) -> UUID {
        // Respect a favorite previously saved against either visible source.
        // New favorites are stored against the actual scheduled plan.
        if favorites.favorites.contains(where: {
            $0.itemType == .plan && $0.itemID == plan.id.uuidString
        }) { return plan.id }
        if let template = linkedTemplate(for: plan),
           favorites.favorites.contains(where: {
               $0.itemType == .plan && $0.itemID == template.id.uuidString
           }) { return template.id }
        return plan.id
    }

    private func featuredPlanTile(_ plan: TrainingPlan, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if let onOpenPlan, inspect == nil {
                    Button { onOpenPlan(plan.id) } label: { featuredPlanContent(plan, active: active) }
                } else {
                    ATHLTHStudioLibraryDetailLink(id: plan.id.uuidString) {
                        ScrollView {
                            AdvancedPlannerView(planID: plan.id).padding()
                        }
                        .navigationTitle(plan.title)
                    } label: { featuredPlanContent(plan, active: active) }
                }
            }
            .buttonStyle(.plain)
            HStack {
                LibraryFavoriteButton(kind: .plan, itemID: favoritePlanID(plan).uuidString,
                                      title: plan.title, subtitle: "", icon: "calendar")
                Spacer()
                Menu {
                    scheduledPlanManagementActions(plan)
                    Button { preparePlanShare(plan) } label: {
                        Label(ATHLTHLocalization.choose(english: "Share plan", norwegian: "Del plan"),
                              systemImage: "square.and.arrow.up")
                    }
                    if let template = linkedTemplate(for: plan) {
                        Button { scheduleCompactTemplate(template) } label: {
                            Label(ATHLTHLocalization.choose(english: "Use again", norwegian: "Bruk planen på nytt"),
                                  systemImage: "calendar.badge.plus")
                        }
                    }
                    if active && !planProgress(plan).missed.isEmpty {
                        Button { reviewingPlan = plan } label: {
                            Label(ATHLTHLocalization.choose(english: "Review missed workouts", norwegian: "Gjennomgå manglende økter"),
                                  systemImage: "clock.arrow.circlepath")
                        }
                    }
                    Divider()
                    deletePlanAction(plan, reusable: false)
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(width: 38, height: 38)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                }
            }
        }
        .padding(active ? 18 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(active ? ATHLTHPlanDesign.selectedSurface : Color.white,
                    in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.65), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
    }

    private func featuredPlanContent(_ plan: TrainingPlan, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: active ? "calendar.badge.checkmark" : "calendar.badge.clock")
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .font(.title2)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            Text(plan.title)
                .font(.system(active ? .title2 : .headline, design: .serif, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(ATHLTHLocalization.format(english: "%d weeks", norwegian: "%d uker", plan.weeks.count)
                 + (plan.startDate.map { " · " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            if active {
                let progress = planProgress(plan)
                Text(ATHLTHLocalization.choose(
                    english: "Week \(max(1, progress.currentWeek)) of \(max(1, progress.totalWeeks))",
                    norwegian: "Uke \(max(1, progress.currentWeek)) av \(max(1, progress.totalWeeks))"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if progress.totalSessions > 0 {
                    ProgressView(value: progress.completionFraction)
                        .tint(ATHLTHPlanDesign.accentInk)
                    Text(ATHLTHLocalization.choose(
                        english: "\(progress.completedSessions) of \(progress.totalSessions) workouts completed",
                        norwegian: "\(progress.completedSessions) av \(progress.totalSessions) økter gjennomført"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            } else if session.isTrainingPlanPaused(plan.id) || session.isTrainingPlanDeactivated(plan.id) {
                Text(session.isTrainingPlanPaused(plan.id)
                     ? ATHLTHLocalization.choose(english: "Paused", norwegian: "Pauset")
                     : ATHLTHLocalization.choose(english: "Inactive", norwegian: "Inaktiv"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else if session.trainingPlanStatus(plan) == .completed {
                Text(ATHLTHLocalization.choose(english: "Ended", norwegian: "Avsluttet"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func preparePlanShare(_ plan: TrainingPlan) {
        do {
            preparedShare = try ATHLTHShareDraftFactory.plan(
                plan, library: exerciseLibrary.allExercises,
                ownerID: session.profile.userID
            )
        } catch {
            shareError = error.localizedDescription
        }
    }

    /// All plan actions are still available in the compact 2/3-column
    /// presentation; only the heavy full-width card is replaced.
    private func compactPersonalPlanBody(
        _ plan: TrainingPlan,
        reusable: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: reusable ? "square.stack.3d.up.fill" : "calendar")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 37, height: 37)
                .background(
                    ATHLTHPlanDesign.selectedSurface,
                    in: RoundedRectangle(cornerRadius: 12)
                )
            Text(plan.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(ATHLTHLocalization.format(
                english: "%d weeks", norwegian: "%d uker", plan.weeks.count
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            if !reusable {
                Text(session.isTrainingPlanPaused(plan.id)
                     ? ATHLTHLocalization.choose(english: "Paused", norwegian: "Pauset")
                     : session.isTrainingPlanDeactivated(plan.id)
                        ? ATHLTHLocalization.choose(english: "Inactive", norwegian: "Inaktiv")
                        : session.trainingPlanStatus(plan) == .completed
                            ? ATHLTHLocalization.choose(english: "Ended", norwegian: "Avsluttet")
                            : ATHLTHLocalization.choose(english: "Planned", norwegian: "Planlagt"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            HStack {
                Text(reusable
                    ? ATHLTHLocalization.choose(english: "Use", norwegian: "Bruk")
                    : ATHLTHLocalization.choose(english: "Open", norwegian: "Åpne"))
                Image(systemName: "arrow.up.right")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func scheduleCompactTemplate(_ plan: TrainingPlan) {
        if let created = session.usePlanTemplate(
            plan.id,
            startDate: session.suggestedTrainingPlanStartDate
        ) {
            onOpenPlan?(created.id)
        } else {
            scheduleError = ATHLTHLocalization.choose(
                english: "A plan overlaps the suggested start date. Choose another date.",
                norwegian: "En plan overlapper foreslått startdato. Velg en annen dato."
            )
        }
    }

    private func compactPersonalPlanTile(
        _ plan: TrainingPlan,
        reusable: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if reusable {
                    if let inspect {
                        Button {
                            inspect(plan.id.uuidString, AnyView(
                                ATHLTHReusablePlanLibraryPreview(plan: plan,
                                    onSchedule: { scheduleCompactTemplate(plan) })
                            ))
                        } label: { compactPersonalPlanBody(plan, reusable: true) }
                    } else {
                        Button {
                            scheduleCompactTemplate(plan)
                        } label: {
                            compactPersonalPlanBody(plan, reusable: true)
                        }
                    }
                } else if let onOpenPlan, inspect == nil {
                    Button { onOpenPlan(plan.id) } label: {
                        compactPersonalPlanBody(plan, reusable: false)
                    }
                } else {
                    ATHLTHStudioLibraryDetailLink(id: plan.id.uuidString) {
                        ScrollView {
                            AdvancedPlannerView(planID: plan.id)
                                .padding()
                        }
                        .navigationTitle(plan.title)
                    } label: {
                        compactPersonalPlanBody(plan, reusable: false)
                    }
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 4) {
                LibraryFavoriteButton(
                    kind: .plan,
                    itemID: (reusable ? plan.id : favoritePlanID(plan)).uuidString,
                    title: plan.title,
                    subtitle: "",
                    icon: "calendar"
                )
                Spacer(minLength: 4)
                Menu {
                    if !reusable { scheduledPlanManagementActions(plan) }
                    if reusable {
                        editPlanAction(plan)
                        Button {
                            scheduleCompactTemplate(plan)
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Schedule plan", norwegian: "Bruk planen"
                                ),
                                systemImage: "calendar.badge.plus"
                            )
                        }
                    }
                    Button { preparePlanShare(plan) } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Share plan", norwegian: "Del plan"
                            ),
                            systemImage: "square.and.arrow.up"
                        )
                    }
                    if !reusable, let template = linkedTemplate(for: plan) {
                        Button { scheduleCompactTemplate(template) } label: {
                            Label(ATHLTHLocalization.choose(english: "Use again", norwegian: "Bruk planen på nytt"),
                                  systemImage: "calendar.badge.plus")
                        }
                    }
                    if !reusable && !planProgress(plan).missed.isEmpty {
                        Button { reviewingPlan = plan } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Review missed workouts",
                                    norwegian: "Gjennomgå manglende økter"
                                ),
                                systemImage: "clock.arrow.circlepath"
                            )
                        }
                    }
                    Divider()
                    deletePlanAction(plan, reusable: reusable)
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(width: 36, height: 36)
                        .background(
                            ATHLTHPlanDesign.selectedSurface,
                            in: Circle()
                        )
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.7), lineWidth: 0.8)
        }
    }

    private func templateCard(
        _ template: TrainingPlan
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accent)
                    .frame(width: 48, height: 48)
                    .background(
                        ATHLTHTheme.accentSoft,
                        in: RoundedRectangle(
                            cornerRadius: 15,
                            style: .continuous
                        )
                    )

                VStack(alignment: .leading, spacing: 5) {
                    Text(ATHLTHLocalization.choose(
                        english: "SAVED PLAN", norwegian: "LAGRET PLAN"
                    ))
                        .font(.caption2.weight(.bold))
                        .tracking(1.4)
                        .foregroundStyle(ATHLTHTheme.accent)

                    Text(template.title)
                        .font(.headline)
                        .foregroundStyle(ATHLTHTheme.primaryText)

                    Text(
                        ATHLTHLocalization.format(
                                english: "%d weeks · ready to schedule",
                                norwegian: "%d uker · klar til planlegging",
                                template.weeks.count
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }

                Spacer()
                LibraryFavoriteButton(kind: .plan,
                    itemID: template.id.uuidString, title: template.title,
                    subtitle: "", icon: "calendar")

                Menu {
                    editPlanAction(template)
                    Divider()
                    deletePlanAction(template, reusable: true)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(width: 38, height: 38)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                }
                .buttonStyle(.plain)
            }

            if !template.summary.isEmpty {
                Text(template.summary)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(2)
            }

            Button {
                if let created = session.usePlanTemplate(
                    template.id,
                    startDate:
                        session.suggestedTrainingPlanStartDate
                ) {
                    onOpenPlan?(created.id)
                } else {
                    scheduleError = ATHLTHLocalization.choose(
                        english: "Another plan overlaps the suggested start date. Choose a different date when creating or scheduling the plan.",
                        norwegian: "En annen plan overlapper foreslått startdato. Velg en annen periode for planen."
                    )
                }
            } label: {
                HStack {
                    Label(
                        "Schedule Plan",
                        systemImage: "calendar.badge.plus"
                    )
                    .font(.subheadline.weight(.semibold))

                    Spacer()

                    Image(systemName: "arrow.right")
                        .font(.caption.bold())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(
                    LinearGradient(
                        colors: [
                            ATHLTHTheme.accent,
                            ATHLTHTheme.accentDeep
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: RoundedRectangle(
                        cornerRadius: 14,
                        style: .continuous
                    )
                )
            }
            .buttonStyle(.plain)

            Button {
                preparePlanShare(template)
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Share plan", norwegian: "Del plan"
                    ),
                    systemImage: "square.and.arrow.up"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 39)
            }
            .buttonStyle(.bordered)
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [
                    Color.white.opacity(0.96),
                    ATHLTHTheme.accent.opacity(0.035)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.94),
                lineWidth: 1
            )
        }
        .shadow(
            color: ATHLTHTheme.accentDeep.opacity(0.035),
            radius: 13,
            y: 6
        )
    }

    private func planProgress(
        _ plan: TrainingPlan
    ) -> TrainingPlanProgressSnapshot {
        session.trainingPlanProgress(
            plan,
            healthWorkouts: health.workouts,
            strengthHistory: strengthWorkout.workoutHistory
        )
    }


    private func planSectionHeader(
        _ title: String,
        detail: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.caption2.weight(.bold))
                .tracking(1.8)
                .foregroundStyle(ATHLTHTheme.mutedText)

            Text(detail)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(
                    ATHLTHTheme.primaryText.opacity(0.72)
                )
        }
        .padding(.top, 2)
    }





}


struct MissedWorkoutsReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var subscriptionStore: SubscriptionStore

    let planID: UUID

    @State private var actionError: String?
    @State private var pendingRecoveryWarning: TrainingPlanSessionOccurrence?
    @State private var showingCoach = false
    @State private var showingSubscriptionOffer = false

    private var plan: TrainingPlan? {
        session.trainingPlan(withID: planID)
    }

    private var progress: TrainingPlanProgressSnapshot? {
        guard let plan else { return nil }

        return session.trainingPlanProgress(
            plan,
            healthWorkouts: health.workouts,
            strengthHistory: strengthWorkout.workoutHistory
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let plan, let progress {
                        LibraryPremiumIntro(
                            eyebrow: "PLAN REVIEW",
                            title:
                                progress.missed.isEmpty
                                    ? "You’re caught up"
                                    : "Missed workouts",
                            subtitle:
                                progress.missed.isEmpty
                                    ? "There are no unresolved workouts in \(plan.title)."
                                    : "Decide what happens next. ATHLTH will never move or mark a missed workout without you choosing.",
                            icon: "clock.arrow.circlepath",
                            accent:
                                progress.missed.isEmpty
                                    ? ATHLTHTheme.vitality
                                    : Color.orange
                        ) {
                            HStack(spacing: 8) {
                                LibraryStatPill(
                                    value:
                                        "\(progress.completedSessions)",
                                    label: "completed",
                                    icon: "checkmark",
                                    tint: ATHLTHTheme.vitality
                                )

                                LibraryStatPill(
                                    value:
                                        "\(progress.missed.count)",
                                    label: "to review",
                                    icon: "clock",
                                    tint: Color.orange
                                )
                            }
                        }

                        if progress.missed.isEmpty {
                            VStack(spacing: 12) {
                                Image(
                                    systemName:
                                        "checkmark.circle.fill"
                                )
                                .font(.system(size: 34))
                                .foregroundStyle(
                                    ATHLTHTheme.vitality
                                )

                                Text(ATHLTHLocalization.choose(
                                    english: "Nothing needs your attention",
                                    norwegian: "Alt er i rute"
                                ))
                                    .font(.headline)

                                Text(
                                    ATHLTHLocalization.choose(
                                        english: "Your plan can continue exactly as scheduled.",
                                        norwegian: "Planen kan fortsette som planlagt."
                                    )
                                )
                                .font(.subheadline)
                                .foregroundStyle(
                                    ATHLTHTheme.mutedText
                                )
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 34)
                            .background(
                                Color.white.opacity(0.78),
                                in: RoundedRectangle(
                                    cornerRadius: 24,
                                    style: .continuous
                                )
                            )
                        } else {
                            ForEach(progress.missed) { occurrence in
                                missedCard(occurrence)
                            }

                            if session.activePlan?.id == planID {
                                Button {
                                    openCoach()
                                } label: {
                                    HStack {
                                        Label(
                                            "Ask ATHLTH Coach",
                                            systemImage: "sparkles"
                                        )
                                        .font(.subheadline.weight(.semibold))

                                        Spacer()

                                        Image(systemName: "arrow.right")
                                            .font(.caption.bold())
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 15)
                                    .frame(height: 48)
                                    .background(
                                        ATHLTHTheme.accentDeep,
                                        in: RoundedRectangle(
                                            cornerRadius: 15,
                                            style: .continuous
                                        )
                                    )
                                }
                                .buttonStyle(.plain)

                                Text(
                                    "ATHLTH Coach can review the active plan and suggest broader changes. Nothing changes until you accept the proposal."
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme.mutedText
                                )
                            }
                        }
                    } else {
                        ContentUnavailableView(
                            "Plan unavailable",
                            systemImage: "calendar.badge.exclamationmark",
                            description: Text(
                                "This plan is no longer available."
                            )
                        )
                    }
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(
                ATHLTHPremiumCanvas(
                    accent: Color.orange.opacity(0.18)
                )
            )
            .navigationTitle("Missed Workouts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingCoach) {
                CoachPlanAdaptationView()
            }
            .sheet(isPresented: $showingSubscriptionOffer) {
                SubscriptionOfferView {
                    session.applyStoreKitEntitlement(
                        subscriptionStore.activeEntitlement
                    )

                    if session.canAccess(.aiTrainingPrograms) {
                        showingSubscriptionOffer = false
                        showingCoach = true
                    }
                }
                .environmentObject(subscriptionStore)
            }
            .confirmationDialog(
                ATHLTHLocalization.choose(
                    english: "Strength sessions close together",
                    norwegian: "Styrkeøkter tett på hverandre"
                ),
                isPresented: Binding(
                    get: { pendingRecoveryWarning != nil },
                    set: { shown in
                        if !shown { pendingRecoveryWarning = nil }
                    }
                ),
                titleVisibility: .visible
            ) {
                if let occurrence = pendingRecoveryWarning {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Move anyway",
                            norwegian: "Flytt likevel"
                        )
                    ) {
                        moveToTomorrow(occurrence)
                        pendingRecoveryWarning = nil
                    }
                }
                Button(
                    ATHLTHLocalization.choose(
                        english: "Keep schedule",
                        norwegian: "Behold planen"
                    ),
                    role: .cancel
                ) {
                    pendingRecoveryWarning = nil
                }
            } message: {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Another strength workout is planned on this day or the day before/after. Consider recovery before moving.",
                        norwegian: "En annen styrkeøkt er planlagt samme dag eller dagen før/etter. Vurder restitusjonen før du flytter."
                    )
                )
            }
            .alert(
                "Could not update workout",
                isPresented: Binding(
                    get: { actionError != nil },
                    set: { shown in
                        if !shown {
                            actionError = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(actionError ?? "")
            }
        }
    }

    private func missedCard(
        _ occurrence: TrainingPlanSessionOccurrence
    ) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 12) {
                Image(
                    systemName:
                        occurrence.session.kind.systemImage
                )
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.orange)
                .frame(width: 44, height: 44)
                .background(
                    Color.orange.opacity(0.09),
                    in: RoundedRectangle(
                        cornerRadius: 14,
                        style: .continuous
                    )
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        occurrence.date.formatted(
                            date: .abbreviated,
                            time: .omitted
                        )
                    )
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.orange)

                    Text(occurrence.session.title)
                        .font(.headline)
                        .foregroundStyle(
                            ATHLTHTheme.primaryText
                        )

                    Text(
                        ATHLTHLocalization.format(
                                english: "Week %d · %@",
                                norwegian: "Uke %d · %@",
                                occurrence.weekNumber,
                                sessionSummary(occurrence.session)
                            )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                }

                Spacer()
            }

            HStack(spacing: 9) {
                Button {
                    if needsRecoveryWarning(whenMoving: occurrence) {
                        pendingRecoveryWarning = occurrence
                    } else {
                        moveToTomorrow(occurrence)
                    }
                } label: {
                    Label(
                        "Tomorrow",
                        systemImage: "arrow.right.circle"
                    )
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                }
                .buttonStyle(.bordered)
                .tint(ATHLTHTheme.accent)

                Button {
                    session.setPlanSessionSkipped(
                        planID: planID,
                        sessionID: occurrence.session.id,
                        skipped: true
                    )
                } label: {
                    Label(
                        "Skip",
                        systemImage: "forward.end"
                    )
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                }
                .buttonStyle(.bordered)
                .tint(ATHLTHTheme.mutedText)
            }
        }
        .padding(15)
        .background(
            Color.white.opacity(0.86),
            in: RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
            .stroke(
                Color.orange.opacity(0.09),
                lineWidth: 0.8
            )
        }
    }

    private func needsRecoveryWarning(
        whenMoving occurrence: TrainingPlanSessionOccurrence
    ) -> Bool {
        guard occurrence.session.kind == .strength,
              let plan,
              let start = plan.startDate
        else { return false }

        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(
            for: calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        )
        let firstDay = calendar.startOfDay(for: start)

        for (weekIndex, week) in plan.weeks.enumerated() {
            for day in week.days {
                let plannedDay = calendar.date(
                    byAdding: .day,
                    value: weekIndex * 7 + max(day.dayIndex - 1, 0),
                    to: firstDay
                ) ?? firstDay

                for workout in day.sessions
                where workout.id != occurrence.session.id && workout.kind == .strength {
                    let existingDay = calendar.startOfDay(
                        for: workout.scheduledStart ?? plannedDay
                    )
                    let gap = calendar.dateComponents(
                        [.day], from: tomorrow, to: existingDay
                    ).day ?? Int.max
                    if abs(gap) <= 1 {
                        return true
                    }
                }
            }
        }
        return false
    }

    private func moveToTomorrow(
        _ occurrence: TrainingPlanSessionOccurrence
    ) {
        let tomorrow =
            Calendar.current.date(
                byAdding: .day,
                value: 1,
                to: Date()
            ) ?? Date()

        guard session.movePlanSession(
            planID: planID,
            sessionID: occurrence.session.id,
            to: tomorrow
        ) else {
            actionError =
                "This workout cannot be moved to tomorrow because that date is outside the plan window."
            return
        }
    }

    private func openCoach() {
        guard session.canAccess(.aiTrainingPrograms) else {
            showingSubscriptionOffer = true
            return
        }

        showingCoach = true
    }

    private func sessionSummary(
        _ planned: PlannedSession
    ) -> String {
        var parts: [String] = []

        if let duration = planned.durationMinutes {
            parts.append("\(duration) min")
        }

        if !planned.exercises.isEmpty {
            parts.append(
                "\(planned.exercises.count) exercises"
            )
        }

        if let distance =
                planned.targetDistanceKilometers {
            parts.append(
                String(
                    format: "%.1f km",
                    distance
                )
            )
        }

        return parts.isEmpty
            ? planned.kind.title
            : parts.joined(separator: " · ")
    }
}

/// Favorites reuse the artwork source already selected by ExerciseArtwork.
/// An exercise without an image keeps the existing favorite-row icon.
enum LibraryFavoriteExerciseArtworkPolicy {
    static func hasArtwork(
        imageURL: URL?,
        isNativeATHLTH: Bool,
        sourceIdentifier: String?
    ) -> Bool {
        imageURL != nil ||
            (isNativeATHLTH &&
             sourceIdentifier?.hasPrefix("athlth-core-") == true)
    }
}

struct LibraryFavoritesView: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var recents: LibraryRecentsStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var session: AppSessionStore

    let onStartRunning: ((RunningWorkoutTemplate) -> Void)?
    let initialKind: LibraryFavoriteKind?

    init(
        onStartRunning: ((RunningWorkoutTemplate) -> Void)? = nil,
        initialKind: LibraryFavoriteKind? = nil
    ) {
        self.onStartRunning = onStartRunning
        self.initialKind = initialKind
    }

    @StateObject private var planLibrary = TrainingPlanLibraryStore()
    @StateObject private var workoutLibrary =
        WorkoutTemplateCatalogStore()
    @State private var selectedKind: LibraryFavoriteKind?
    @State private var ownExerciseFavoritesOnly = false
    @State private var eligibleCompoundIDs: Set<String> = []
    @State private var ownedCompoundIDs: Set<String> = []
    @State private var compoundAccount: UUID?
    @State private var libraryWidth: CGFloat = 390
    @State private var searchQuery = ""
    @State private var visibleLimit = ATHLTHLibraryPagination.pageSize
    @State private var visibleStartIndex = 0
    @State private var alphabetJumpRevision = 0
    @State private var lastOpenedFavoriteID: String?
    @State private var pendingFavoriteReturnID: String?

    private var favoriteColumns: [GridItem] {
        ATHLTHLibraryResponsiveLayout.columns(
            mode: .list,
            width: libraryWidth,
            reservedHorizontalSpace: 36
        )
    }

    private var eligibleFavorites: [LibraryFavoriteRecord] {
        favorites.favorites.filter { item in
            if let id = UUID(uuidString: item.itemID) {
                switch item.itemType {
                case .plan:
                    if let plan = (session.planTemplates + session.trainingPlans).first(where: { $0.id == id }),
                       social.isMarketplaceCreatorBlocked(plan.sharedSourceOwnerID) { return false }
                case .workout:
                    if let workout = session.savedWorkoutTemplates.first(where: { $0.id == id }),
                       social.isMarketplaceCreatorBlocked(workout.sharedSourceOwnerID) { return false }
                case .route:
                    if let route = session.savedRoutes.first(where: { $0.id == id || $0.sharedSourceRouteID == id }),
                       social.isMarketplaceCreatorBlocked(route.sharedSourceOwnerID ?? route.ownerID) { return false }
                case .exercise: break
                }
            }
            guard item.itemType == .exercise else { return true }
            if item.itemID.hasPrefix("athlth-main:") || item.itemID.hasPrefix("athlth-personal-main:") {
                return compoundAccount == session.profile.userID && eligibleCompoundIDs.contains(item.itemID)
            }
            if let id = UUID(uuidString: item.itemID), let entry = exerciseLibrary.entry(withID: id) {
                return !social.isMarketplaceCreatorBlocked(entry.exercise.originalCreatorID ?? entry.exercise.ownerID) &&
                    !ExerciseLibraryStore.isRetiredNativeDuplicate(entry) &&
                    ATHLTHFreeStrengthLibraryPresentation.includesInExerciseResults(sourceIdentifier: entry.sourceIdentifier)
            }
            // Preserve unknown remote exercise favorites until their source loads.
            return true
        }
    }

    private enum FavoriteCatalog: Hashable { case exercise, workout, plan, compound }

    private struct FavoriteCatalogRequest: Equatable {
        let owner: UUID
        let catalogs: Set<FavoriteCatalog>
    }

    private var neededCatalogs: Set<FavoriteCatalog> {
        let kind = initialKind ?? (ownExerciseFavoritesOnly ? .exercise : selectedKind)
        var catalogs = Set<FavoriteCatalog>()
        for item in favorites.favorites where item.userID == session.profile.userID {
            guard kind == nil || item.itemType == kind else { continue }
            switch item.itemType {
            case .exercise:
                if item.itemID.hasPrefix("athlth-main:") || item.itemID.hasPrefix("athlth-personal-main:") {
                    catalogs.insert(.compound)
                } else {
                    catalogs.insert(.exercise)
                }
            case .plan: catalogs.insert(.plan)
            case .workout: catalogs.insert(.workout)
            case .route: break
            }
        }
        return catalogs
    }

    private func refreshCompoundFavorites() {
        guard session.signedIn, initialKind == nil || initialKind == .exercise else {
            eligibleCompoundIDs = []; ownedCompoundIDs = []; compoundAccount = nil; return
        }
        let owner = session.profile.userID
        guard neededCatalogs.contains(.compound) else { return }
        let items = ATHLTHCompoundExerciseCatalog.build(
            running: RunningWorkoutLibraryStore.builtInTemplates,
            workoutCatalog: workoutLibrary.entries,
            saved: ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: owner)
        )
        let blockedWorkouts = Set(session.savedWorkoutTemplates.filter { social.isMarketplaceCreatorBlocked($0.sharedSourceOwnerID) }.map(\.id))
        let allowed = items.filter { blockedWorkouts.isDisjoint(with: $0.sourceIDs) }
        eligibleCompoundIDs = Set(allowed.map(\.id))
        ownedCompoundIDs = Set(allowed.filter(\.isPersonal).map(\.id))
        compoundAccount = owner
    }

    private func displayedFavorites(from eligibleFavorites: [LibraryFavoriteRecord]) -> [LibraryFavoriteRecord] {
        let kindFiltered: [LibraryFavoriteRecord]
        if let kind = initialKind ?? selectedKind {
            kindFiltered = eligibleFavorites.filter { $0.itemType == kind }
        } else {
            kindFiltered = eligibleFavorites
        }
        let normalizedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let searchMatches = kindFiltered.filter {
            normalizedQuery.isEmpty ||
            $0.title.localizedStandardContains(normalizedQuery) ||
            ($0.subtitle ?? "").localizedStandardContains(normalizedQuery)
        }
        let visible: [LibraryFavoriteRecord]
        if ownExerciseFavoritesOnly && initialKind == nil {
            let ownedIDs = Set(exerciseLibrary.customExercises.map(\.id))
            visible = searchMatches.filter {
                $0.itemType == .exercise &&
                    (UUID(uuidString: $0.itemID).map { ownedIDs.contains($0) } == true ||
                     (compoundAccount == session.profile.userID && ownedCompoundIDs.contains($0.itemID)))
            }
        } else {
            visible = searchMatches
        }
        // Favorites also uses alphabetic order across the complete collection.
        return ATHLTHLibraryAlphabetSort.sorted(visible) { $0.title }
    }

    var body: some View {
        let catalogs = neededCatalogs
        let eligible = eligibleFavorites
        let matches = displayedFavorites(from: eligible)
        let page = ATHLTHLibraryAlphabetWindow.visible(
            matches, start: visibleStartIndex, limit: visibleLimit
        )
        let alphabet = ATHLTHLibraryAlphabetLookup(
            items: matches, id: { $0.id }, title: { $0.title }
        )
        return ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if initialKind == nil {
                LibraryPremiumIntro(
                    eyebrow: ATHLTHLocalization.choose(
                        english: "FAVORITES", norwegian: "FAVORITTER"
                    ),
                    title: ATHLTHLocalization.choose(
                        english: "Your fastest way back", norwegian: "Alt du har lagret"
                    ),
                    subtitle: ATHLTHLocalization.choose(
                        english: "Keep the plans, workouts, exercises and routes you return to most in one place.",
                        norwegian: "Planene, øktene, øvelsene og rutene du bruker mest, samlet på ett sted."
                    ),
                    icon: "star.fill",
                    accent: ATHLTHTheme.premiumGold
                ) {
                    HStack(spacing: 8) {
                        LibraryStatPill(
                            value: "\(eligible.count)",
                            label: ATHLTHLocalization.choose(
                                english: "saved", norwegian: "lagret"
                            ),
                            icon: "star.fill",
                            tint: ATHLTHTheme.premiumGold
                        )

                        if let selectedKind {
                            LibraryStatPill(
                                value: "\(eligible.filter { $0.itemType == selectedKind }.count)",
                                label: selectedKind.title.lowercased(),
                                icon: selectedKind.systemImage,
                                tint: favoriteTint(selectedKind)
                            )
                        } else {
                            LibraryStatPill(
                                value: "\(Set(eligible.map(\.itemType)).count)",
                                label: ATHLTHLocalization.choose(
                                    english: "types", norwegian: "typer"
                                ),
                                icon: "square.grid.2x2.fill",
                                tint: ATHLTHTheme.accent
                            )
                        }
                    }
                }
                }

                if initialKind == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        favoriteFilter(
                            ATHLTHLocalization.choose(
                                english: "All", norwegian: "Alle"
                            ),
                            icon: "sparkles",
                            selected: selectedKind == nil && !ownExerciseFavoritesOnly
                        ) {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                selectedKind = nil
                                ownExerciseFavoritesOnly = false
                            }
                        }

                        favoriteFilter(
                            ATHLTHLocalization.choose(
                                english: "My exercises", norwegian: "Egne øvelser"
                            ),
                            icon: "person.crop.square",
                            selected: ownExerciseFavoritesOnly
                        ) {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                ownExerciseFavoritesOnly.toggle()
                                selectedKind = nil
                            }
                        }

                        ForEach(LibraryFavoriteKind.allCases) { kind in
                            favoriteFilter(
                                kind.title,
                                icon: kind.systemImage,
                                selected: selectedKind == kind
                            ) {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    selectedKind = kind
                                    ownExerciseFavoritesOnly = false
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.trailing, 42)
                }
                .padding(.trailing, -(alphabet.targets.isEmpty ? 18 : 42))
                }

                if favorites.pendingSyncCount > 0 {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Text(ATHLTHLocalization.choose(
                            english: "\(favorites.pendingSyncCount) favorite changes awaiting sync",
                            norwegian: "\(favorites.pendingSyncCount) favorittendringer venter på synkronisering"
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Spacer(minLength: 4)
                        Button(ATHLTHLocalization.choose(
                            english: "Retry", norwegian: "Prøv igjen"
                        )) {
                            Task { await favorites.refresh(force: true) }
                        }
                        .font(.caption.weight(.semibold))
                        .disabled(favorites.isLoading)
                    }
                    .padding(12)
                    .background(ATHLTHPlanDesign.surface,
                                in: RoundedRectangle(cornerRadius: 14))
                }

                ATHLTHLibrarySearchField(
                    text: $searchQuery,
                    englishPlaceholder: "Search favorites",
                    norwegianPlaceholder: "Søk i favoritter"
                )

                if matches.isEmpty {
                    VStack(spacing: 15) {
                        Image(systemName: "star")
                            .font(.system(size: 27, weight: .medium))
                            .foregroundStyle(
                                ATHLTHTheme.premiumGold
                            )
                            .frame(width: 66, height: 66)
                            .background(
                                ATHLTHTheme.premiumGold.opacity(0.10),
                                in: Circle()
                            )

                        VStack(spacing: 5) {
                            Text(ATHLTHLocalization.choose(
                                english: "Nothing saved here yet",
                                norwegian: "Ingen lagrede favoritter ennå"
                            ))
                                .font(.title3.weight(.semibold))

                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Tap the star on a plan, workout, exercise or route and it will appear here.",
                                    norwegian: "Trykk på stjernen ved en plan, økt, øvelse eller rute for å lagre den her."
                                )
                            )
                            .font(.subheadline)
                            .foregroundStyle(
                                ATHLTHTheme.mutedText
                            )
                            .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 34)
                    .padding(.horizontal, 22)
                    .background(
                        Color.white.opacity(0.78),
                        in: RoundedRectangle(
                            cornerRadius: 25,
                            style: .continuous
                        )
                    )
                } else {
                    LazyVGrid(columns: favoriteColumns, spacing: 10) {
                        ForEach(page) { item in
                            HStack(spacing: 8) {
                                ATHLTHStudioLibraryDetailLink(id: item.id) {
                                    favoriteDestination(item)
                                        .onAppear { lastOpenedFavoriteID = item.id }
                                } label: {
                                    favoriteRow(
                                        item,
                                        exerciseEntry: item.itemType == .exercise
                                            ? UUID(uuidString: item.itemID).flatMap { exerciseLibrary.entry(withID: $0) }
                                            : nil
                                    )
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(
                                    TapGesture().onEnded {
                                        recents.markUsed(
                                            item.itemType,
                                            itemID: item.itemID,
                                            title: item.title,
                                            subtitle: item.subtitle,
                                            icon: item.icon
                                        )
                                    }
                                )

                                LibraryFavoriteButton(
                                    kind: item.itemType,
                                    itemID: item.itemID,
                                    title: item.title,
                                    subtitle: item.subtitle,
                                    icon: item.icon
                                )
                            }
                            .id(item.id)
                            .onAppear {
                                let end = min(matches.count, visibleStartIndex + visibleLimit)
                                let start = max(visibleStartIndex, end - 12)
                                guard start >= 0, start < end, end < matches.count,
                                      matches[start..<end].contains(where: { $0.id == item.id }) else { return }
                                visibleLimit += ATHLTHLibraryPagination.pageSize
                            }
                        }
                    }
                    ATHLTHLibraryLoadMoreButton(
                        shown: page.count,
                        total: ATHLTHLibraryAlphabetWindow.remaining(
                            total: matches.count, start: visibleStartIndex
                        )
                    ) {
                        visibleLimit += ATHLTHLibraryPagination.pageSize
                    }
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, alphabet.targets.isEmpty ? 18 : 42)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
        }
        .id(alphabetJumpRevision)
        .task(id: pendingFavoriteReturnID) {
            guard let id = pendingFavoriteReturnID else { return }
            guard let index = matches.firstIndex(where: { $0.id == id }) else {
                pendingFavoriteReturnID = nil
                return
            }
            if index < visibleStartIndex {
                visibleStartIndex = max(0, index - 12)
                visibleLimit = ATHLTHLibraryPagination.pageSize
            } else if index >= visibleStartIndex + visibleLimit {
                visibleLimit = index - visibleStartIndex + ATHLTHLibraryPagination.pageSize
            }
            await Task.yield()
            guard !Task.isCancelled, pendingFavoriteReturnID == id else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { proxy.scrollTo(id, anchor: .top) }
            pendingFavoriteReturnID = nil
        }
        .overlay(alignment: .trailing) {
            if !alphabet.targets.isEmpty {
                ATHLTHExerciseAlphabetIndex(targets: alphabet.targets) { target in
                    guard let index = alphabet.index(for: target) else { return }
                    lastOpenedFavoriteID = nil
                    pendingFavoriteReturnID = nil
                    visibleStartIndex = index
                    visibleLimit = ATHLTHLibraryPagination.pageSize
                    alphabetJumpRevision += 1
                }
                .padding(.trailing, 6)
            }
        }
        .onChange(of: searchQuery) { _, _ in
            lastOpenedFavoriteID = nil
            pendingFavoriteReturnID = nil
            // Search must not recreate the ScrollView that owns TextField.
            // Reserve alphabetJumpRevision for explicit letter-index taps.
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onChange(of: selectedKind) { _, _ in
            lastOpenedFavoriteID = nil
            pendingFavoriteReturnID = nil
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onChange(of: ownExerciseFavoritesOnly) { _, _ in
            lastOpenedFavoriteID = nil
            pendingFavoriteReturnID = nil
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) {
            libraryWidth = $0
        }
        .background(
            ATHLTHPremiumCanvas(
                accent: ATHLTHTheme.premiumGold.opacity(0.20)
            )
        )
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Favorites", norwegian: "Favoritter"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let id = lastOpenedFavoriteID {
                pendingFavoriteReturnID = id
                lastOpenedFavoriteID = nil
            }
        }
        .onChange(of: session.profile.userID) { _, _ in
            lastOpenedFavoriteID = nil
            pendingFavoriteReturnID = nil
            visibleStartIndex = 0
            visibleLimit = ATHLTHLibraryPagination.pageSize
        }
        .onChange(of: workoutLibrary.entries) { _, _ in refreshCompoundFavorites() }
        .onReceive(NotificationCenter.default.publisher(for: .athlthTrainingDataDidChange)) { notification in
            if notification.object as? UUID == session.profile.userID { refreshCompoundFavorites() }
        }
        .task(id: session.profile.userID) {
            refreshCompoundFavorites()
            recents.refresh()
            await favorites.refresh()
        }
        .task(id: FavoriteCatalogRequest(owner: session.profile.userID, catalogs: catalogs)) {
            async let plans: Void = catalogs.contains(.plan) ? planLibrary.refresh() : ()
            async let exercises: Void = catalogs.contains(.exercise) ? exerciseLibrary.refresh() : ()
            async let workouts: Void = (catalogs.contains(.workout) || catalogs.contains(.compound))
                ? workoutLibrary.refresh() : ()
            _ = await (plans, exercises, workouts)
            if catalogs.contains(.compound), !Task.isCancelled { refreshCompoundFavorites() }
        }
        }
    }

    @ViewBuilder
    private func favoriteDestination(
        _ item: LibraryFavoriteRecord
    ) -> some View {
        switch item.itemType {
        case .plan:
            if let entry = planLibrary.entries.first(
                where: {
                    $0.id.uuidString
                        .caseInsensitiveCompare(item.itemID)
                        == .orderedSame
                }
            ) {
                TrainingPlanCatalogDetailView(entry: entry)
            } else if let id = UUID(uuidString: item.itemID),
                      session.trainingPlans.contains(where: { $0.id == id }) {
                ScrollView {
                    AdvancedPlannerView(planID: id)
                        .padding()
                }
            } else if let id = UUID(uuidString: item.itemID),
                      let plan = session.planTemplates.first(where: { $0.id == id }) {
                ATHLTHReusablePlanLibraryPreview(plan: plan, onSchedule: nil)
            } else {
                MyTrainingPlansLibraryView()
            }

        case .workout:
            if let id = UUID(uuidString: item.itemID),
               let workout = runningLibrary.allTemplates.first(
                    where: { $0.id == id }
               ) {
                RunningWorkoutDetailView(
                    workout: workout,
                    selectionTitle: nil,
                    onSelect: nil,
                    onStart: onStartRunning
                )
            } else if let id =
                        UUID(uuidString: item.itemID),
                      let workout =
                        workoutLibrary.entries.first(
                            where: { $0.id == id }
                        ) {
                WorkoutTemplateDetailView(
                    entry: workout
                )
            } else if let id = UUID(uuidString: item.itemID),
                      session.personalWorkoutTemplates.contains(where: { $0.id == id }) {
                MyWorkoutTemplatesView()
            } else {
                WorkoutTemplateLibraryView()
            }

        case .exercise:
            if let id = UUID(uuidString: item.itemID),
               let entry = exerciseLibrary.entry(withID: id) {
                ExerciseDetailView(
                    entry: entry,
                    selectionTitle: nil,
                    onSelect: nil
                )
            } else if item.itemID.hasPrefix("athlth-main:") ||
                      item.itemID.hasPrefix("athlth-personal-main:") {
                let available = ATHLTHCompoundExerciseCatalog.build(
                    running: RunningWorkoutLibraryStore.builtInTemplates,
                    workoutCatalog: workoutLibrary.entries,
                    saved: ATHLTHWorkoutMainSectionLibrary.explicitExercises(
                        userID: session.profile.userID
                    )
                )
                if let match = available.first(where: { $0.id == item.itemID }) {
                    ATHLTHCompoundExerciseDetailView(exercise: match)
                } else {
                    ATHLTHCompoundExerciseLibraryView()
                }
            } else {
                ExerciseLibraryView(source: .library)
            }

        case .route:
            if let id = UUID(uuidString: item.itemID),
               let saved = session.savedRoutes.first(
                    where: { $0.id == id }
               ) {
                RouteDetailView(route: saved)
            } else if let id = UUID(uuidString: item.itemID) {
                RouteLibraryDetailLoader(routeID: id, sourceType: "auto")
            } else {
                RouteLibraryListView(source: .database)
            }
        }
    }

    private func favoriteFilter(
        _ title: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption2.weight(.bold))

                Text(title)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(
                selected
                    ? Color.white
                    : ATHLTHTheme.primaryText.opacity(0.80)
            )
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(
                selected
                    ? ATHLTHTheme.accentDeep
                    : Color.white.opacity(0.84),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .stroke(
                        selected
                            ? Color.white.opacity(0.16)
                            : Color.black.opacity(0.035),
                        lineWidth: 0.8
                    )
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func favoriteArtwork(
        for item: LibraryFavoriteRecord,
        exerciseEntry: ExerciseLibraryEntry?
    ) -> some View {
        let tint = favoriteTint(item.itemType)

        if item.itemType == .exercise,
           let exerciseEntry,
           LibraryFavoriteExerciseArtworkPolicy.hasArtwork(
               imageURL: exerciseEntry.imageStartURL,
               isNativeATHLTH: exerciseEntry.source == .athlthCatalog,
               sourceIdentifier: exerciseEntry.sourceIdentifier
           ) {
            // Same cached/bundled images and native artwork as the exercise
            // library, including its failed-image placeholder.
            ExerciseArtwork(entry: exerciseEntry, size: 46)
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.75), lineWidth: 0.8)
                }
                .accessibilityHidden(true)
        } else {
            Image(
                systemName: item.icon ?? item.itemType.systemImage
            )
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 46, height: 46)
            .background(
                tint.opacity(0.10),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .accessibilityHidden(true)
        }
    }

    private func favoriteRow(
        _ item: LibraryFavoriteRecord,
        exerciseEntry: ExerciseLibraryEntry?
    ) -> some View {
        let tint = favoriteTint(item.itemType)

        return HStack(spacing: 13) {
            favoriteArtwork(for: item, exerciseEntry: exerciseEntry)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.itemType.title.uppercased())
                        .font(.system(size: 8, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(tint)

                    if item.itemType == .exercise,
                       exerciseEntry?.source == .custom {
                        Text(ATHLTHLocalization.choose(
                            english: "MY OWN", norwegian: "EGEN"
                        ))
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(ATHLTHTheme.premiumGoldSoft, in: Capsule())
                    }
                }

                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(2)

                Text(
                    item.subtitle ??
                    item.itemType.title
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            Image(systemName: "arrow.right")
                .font(.caption.bold())
                .foregroundStyle(tint)
                .frame(width: 29, height: 29)
                .background(
                    tint.opacity(0.08),
                    in: Circle()
                )
        }
        .padding(14)
        .background(
            LinearGradient(
                colors: [
                    Color.white.opacity(0.96),
                    tint.opacity(0.025)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(
                cornerRadius: 21,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 21,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.94),
                lineWidth: 0.8
            )
        }
    }


    private func favoriteTint(
        _ kind: LibraryFavoriteKind
    ) -> Color {
        switch kind {
        case .plan:
            return Color.orange
        case .workout:
            return ATHLTHTheme.vitality
        case .exercise:
            return Color.indigo
        case .route:
            return Color.green
        }
    }
}


/// A reusable template can be inspected without creating a scheduled copy.
private struct ATHLTHReusablePlanLibraryPreview: View {
    let plan: TrainingPlan
    let onSchedule: (() -> Void)?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Text(plan.title)
                    .font(.title2.weight(.semibold))
                Text(plan.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ForEach(Array(plan.weeks.enumerated()), id: \.offset) { index, week in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(ATHLTHLocalization.choose(
                            english: "Week \(index + 1)", norwegian: "Uke \(index + 1)"))
                            .font(.headline)
                        ForEach(week.days) { day in
                            ForEach(day.sessions) { workout in
                                HStack {
                                    Image(systemName: workout.kind.systemImage)
                                    Text(workout.title)
                                    Spacer(minLength: 0)
                                    Text("\(workout.durationMinutes) min")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(18)
        }
        .background(ATHLTHPlanDesign.canvas)
        .navigationTitle(plan.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if let onSchedule {
                Button(action: onSchedule) {
                    Text(ATHLTHLocalization.choose(english: "Schedule plan", norwegian: "Bruk planen"))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.accentDeep)
                .padding()
            }
        }
    }
}
