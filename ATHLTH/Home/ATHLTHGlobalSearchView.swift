import CoreLocation
import Foundation
import MapKit
import SwiftUI

enum ATHLTHGlobalSearchScope: String, CaseIterable, Identifiable {
    case all = "All"
    case users = "People"
    case library = "Library"
    case exercises = "Exercises"
    case routes = "Routes"
    case groups = "Clubs"
    case events = "Events"
    case challenges = "Challenges"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .all:
            return ATHLTHLocalization.format(
                english: "All",
                norwegian: "Alle"
            )
        case .users:
            return ATHLTHLocalization.format(
                english: "People",
                norwegian: "Brukere"
            )
        case .library:
            return ATHLTHLocalization.choose(english: "Training library", norwegian: "Treningsbibliotek")
        case .exercises:
            return ATHLTHLocalization.format(
                english: "Exercises",
                norwegian: "Øvelser"
            )
        case .routes:
            return ATHLTHLocalization.format(
                english: "Routes",
                norwegian: "Ruter"
            )
        case .groups:
            return ATHLTHLocalization.format(
                english: "Clubs",
                norwegian: "Klubber"
            )
        case .events:
            return ATHLTHLocalization.format(
                english: "Events",
                norwegian: "Arrangementer"
            )
        case .challenges:
            return ATHLTHLocalization.format(
                english: "Challenges",
                norwegian: "Utfordringer"
            )
        }
    }

    var icon: String {
        switch self {
        case .all: return "sparkles"
        case .users: return "person.2.fill"
        case .library: return "books.vertical"
        case .exercises: return "dumbbell.fill"
        case .routes: return "map.fill"
        case .groups: return "person.3.fill"
        case .events: return "calendar"
        case .challenges: return "flag.checkered"
        }
    }
}

// Estimated travel times shown in search results, not recorded workout
// durations. Assumptions: 5 km/h walking, 9 km/h easy running, with a modest
// uphill allowance. Terrain, weather, fitness and stops can change these.
enum ATHLTHSearchRoutePresentation {
    static func estimatedMinutes(
        distanceKilometers: Double,
        ascentMeters: Double?,
        walking: Bool
    ) -> Int? {
        guard distanceKilometers.isFinite,
              distanceKilometers > 0 else { return nil }
        let ascent = ascentMeters.flatMap { $0.isFinite ? max(0, $0) : nil } ?? 0
        let baseMinutes = distanceKilometers * (walking ? 12.0 : 60.0 / 9.0)
        let ascentMinutes = ascent / 100.0 * (walking ? 6.0 : 4.0)
        let total = baseMinutes + ascentMinutes
        guard total.isFinite, total < Double(Int.max / 2) else { return nil }
        return max(Int(total.rounded()), 1)
    }

    static func localizedDuration(_ minutes: Int, norwegian: Bool) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let remainder = minutes % 60
        if remainder == 0 { return norwegian ? "\(hours) t" : "\(hours) h" }
        return norwegian
            ? "\(hours) t \(remainder) min"
            : "\(hours) h \(remainder) min"
    }

    static func distance(_ kilometers: Double, norwegian: Bool) -> String {
        guard kilometers.isFinite, kilometers >= 0 else { return "—" }
        let locale = Locale(identifier: norwegian ? "nb_NO" : "en_US")
        let number = kilometers.formatted(
            .number.precision(.fractionLength(1)).locale(locale)
        )
        return "\(number) km"
    }
}

// City names come from the actual route coordinate. 'locality' is a city or
// town; do not substitute 'subAdministrativeArea', which is a municipality.
// A serial queue avoids flooding Apple's reverse-geocoder when search changes.
@MainActor
private final class ATHLTHSearchRouteCityLookup: ObservableObject {
    @Published private(set) var cityNames: [UUID: String] = [:]
    private var completedIDs = Set<UUID>()
    private var pendingIDs = Set<UUID>()
    private var queue: [CommunityRouteRecord] = []
    private var processing = false

    func enqueue(_ route: CommunityRouteRecord) {
        guard !completedIDs.contains(route.id),
              !pendingIDs.contains(route.id),
              CLLocationCoordinate2DIsValid(route.centerCoordinate) else {
            return
        }
        pendingIDs.insert(route.id)
        queue.append(route)
        guard !processing else { return }
        processing = true
        Task { await drainQueue() }
    }

    private func drainQueue() async {
        while !queue.isEmpty {
            let route = queue.removeFirst()
            defer {
                pendingIDs.remove(route.id)
                completedIDs.insert(route.id)
            }
            let location = CLLocation(
                latitude: route.centerLatitude,
                longitude: route.centerLongitude
            )
            do {
                let placemarks = try await CLGeocoder().reverseGeocodeLocation(
                    location,
                    preferredLocale: Locale(identifier: "nb_NO")
                )
                if let city = placemarks.first?.locality?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                    !city.isEmpty {
                    cityNames[route.id] = city
                }
            } catch {
                // Network/geocoder unavailable: omit the city rather than
                // inventing one or displaying an administrative region.
            }
        }
        processing = false
    }
}


// Shared by the global search and the existing library search projection.
enum ATHLTHGlobalLibraryFilter: String, CaseIterable, Identifiable {
    case all, strength, running, walking, exercises, workouts, plans, routes
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return tr("All", "Alle")
        case .strength: return tr("Strength", "Styrke")
        case .running: return tr("Running", "Løping")
        case .walking: return tr("Walking", "Gå")
        case .exercises: return tr("Exercises", "Øvelser")
        case .workouts: return tr("Workouts", "Økter")
        case .plans: return tr("Plans", "Planer")
        case .routes: return tr("Routes", "Ruter")
        }
    }
    var includesRoutes: Bool { self == .all || self == .routes }
    var includesExercises: Bool { [.all, .exercises, .strength, .running, .walking].contains(self) }
    var includesWorkouts: Bool { [.all, .workouts, .strength, .running, .walking].contains(self) }
    var includesPlans: Bool { [.all, .plans, .strength, .running, .walking].contains(self) }
    func matchesActivity(_ category: String) -> Bool {
        let key = category.lowercased()
        switch self {
        case .strength: return key.contains("strength") || key.contains("styrke")
        case .running: return key.contains("running") || key.contains("løp")
        case .walking: return key.contains("walking") || key == "gå"
        default: return true
        }
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

struct ATHLTHGlobalSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var routes: RouteDiscoveryStore
    @EnvironmentObject private var community: CommunityEventStore
    @EnvironmentObject private var challenges: ChallengeStore
    @EnvironmentObject private var groups: CommunityGroupStore
    @StateObject private var routeCities = ATHLTHSearchRouteCityLookup()
    @State private var query: String
    @State private var scope: ATHLTHGlobalSearchScope = .all
    @State private var libraryFilter: ATHLTHGlobalLibraryFilter = .all
    @State private var isSearchingRemote = false
    @State private var quickSelection: QuickHit?
    @State private var recentSearches: [String] = []
    @FocusState private var searchFocused: Bool

    private let embeddedInSideMenu: Bool
    private let onClose: (() -> Void)?
    private let onExpand: ((String) -> Void)?

    init(initialQuery: String = "", embeddedInSideMenu: Bool = false,
         onClose: (() -> Void)? = nil, onExpand: ((String) -> Void)? = nil) {
        _query = State(initialValue: initialQuery)
        self.embeddedInSideMenu = embeddedInSideMenu
        self.onClose = onClose
        self.onExpand = onExpand
    }

    private var cleanQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var normalizedQuery: String { searchKey(cleanQuery) }
    private var remoteSearchTaskID: String {
        (social.currentUserID?.uuidString ?? "") + "|" + scope.rawValue + "|" + libraryFilter.rawValue + "|" + cleanQuery
    }
    private var nearbyLocation: CLLocation? { nil }
    private var searchGraphite: Color { ATHLTHTheme.primaryText }
    private var searchWarmAccent: Color { ATHLTHSidebarPalette.gold }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        Group {
            if embeddedInSideMenu {
                quickSearch
                    .sheet(item: $quickSelection) { hit in
                        NavigationStack {
                            hit.destination()
                                .toolbar { ToolbarItem(placement: .topBarTrailing) {
                                    Button(tr("Close", "Lukk")) { quickSelection = nil }
                                } }
                        }
                    }
            } else {
                NavigationStack {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            searchHeader
                            premiumSearchField
                            filterBar
                            if cleanQuery.isEmpty {
                                searchLanding
                            } else if normalizedQuery.count < 2 {
                                Text(tr("Enter at least two characters.", "Skriv minst to tegn."))
                                    .font(.subheadline).foregroundStyle(ATHLTHTheme.mutedText)
                                    .padding(.vertical, 16)
                            } else {
                                searchResults
                            }
                        }
                        .padding(18)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .background(ATHLTHTheme.canvasTop.ignoresSafeArea())
                    .toolbar(.hidden, for: .navigationBar)
                }
            }
        }
        .task(id: remoteSearchTaskID) { await refreshRemoteSearch() }
        .onSubmit(of: .search) {
            if embeddedInSideMenu { expandSearch() } else { rememberSearch(query); searchFocused = false }
        }
        .onChange(of: social.currentUserID) { _, _ in
            query = ""; recentSearches = []; quickSelection = nil; isSearchingRemote = false
        }
    }

    private func expandSearch() {
        searchFocused = false
        onExpand?(cleanQuery)
    }

    private var searchHeader: some View {
        HStack {
            Text(tr("Search", "Søk"))
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(searchGraphite)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { if let onClose { onClose() } else { dismiss() } } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(ATHLTHTheme.card, in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(searchGraphite)
            .accessibilityLabel(tr("Close search", "Lukk søk"))
        }
    }

    private var premiumSearchField: some View {
        HStack(spacing: embeddedInSideMenu ? 6 : 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(ATHLTHTheme.mutedText)
                .accessibilityHidden(true)
            TextField(embeddedInSideMenu ? tr("Search", "Søk") : tr("Name, club, exercise or route", "Navn, klubb, øvelse eller rute"), text: $query)
                .font(.subheadline)
                .foregroundStyle(searchGraphite)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .accessibilityIdentifier(embeddedInSideMenu ? "athlth-side-menu-search" : "athlth-global-search-field")
            if !query.isEmpty && !embeddedInSideMenu {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .accessibilityLabel(tr("Clear search", "Tøm søk"))
            }
            if embeddedInSideMenu {
                Button(action: expandSearch) {
                    Image(systemName: "arrow.up.right.and.arrow.down.left")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHSidebarPalette.gold)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Open full search", "Åpne utvidet søk"))
                .accessibilityIdentifier("athlth-side-menu-expand-search")
                .keyboardShortcut("f", modifiers: [.command, .shift])
            }
        }
        .padding(.leading, embeddedInSideMenu ? 10 : 16)
        .padding(.trailing, embeddedInSideMenu ? 0 : 8)
        .frame(minHeight: embeddedInSideMenu ? 48 : 54)
        .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(ATHLTHSidebarPalette.gold.opacity(searchFocused ? 0.7 : 0.18), lineWidth: 1) }
    }

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach([ATHLTHGlobalSearchScope.all, .users, .groups, .library, .events, .challenges]) { item in
                        filterChip(item.localizedTitle, icon: item.icon, selected: scope == item) {
                            scope = item; libraryFilter = .all
                        }
                    }
                }
            }
            if scope == .library {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ATHLTHGlobalLibraryFilter.allCases) { filter in
                            filterChip(filter.title, icon: nil, selected: libraryFilter == filter) { libraryFilter = filter }
                        }
                    }
                }
            }
        }
    }

    private func filterChip(_ title: String, icon: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).accessibilityHidden(true) }
                Text(title).fixedSize()
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .foregroundStyle(selected ? Color.white : searchGraphite)
            .background(selected ? ATHLTHTheme.accentDeep : ATHLTHTheme.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var searchLanding: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !recentSearches.isEmpty {
                Text(tr("Recent searches", "Nylige søk")).font(.headline)
                ForEach(recentSearches, id: \.self) { value in
                    HStack {
                        Button { query = value } label: {
                            Label(value, systemImage: "clock").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Button { recentSearches.removeAll { $0 == value } } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                        }.accessibilityLabel(tr("Remove search", "Fjern søk"))
                    }.buttonStyle(.plain).frame(minHeight: 44)
                }
            }
            if scope == .all {
                Text(tr("Search by category", "Søk etter kategori")).font(.headline)
                VStack(spacing: 0) {
                    ForEach([ATHLTHGlobalSearchScope.users, .groups, .library, .events, .challenges]) { item in
                        Button { scope = item; searchFocused = true } label: {
                            searchRow(icon: item.icon, tint: searchWarmAccent, title: item.localizedTitle, subtitle: "")
                        }.buttonStyle(.plain)
                    }
                }
                .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 20))
            } else {
                Text(tr("Search", "Søk") + " · " + (scope == .library ? libraryFilter.title : scope.localizedTitle))
                    .font(.headline)
                Text(tr("Enter a name or keyword to find matches.", "Skriv inn et navn eller søkeord for å finne treff."))
                    .font(.subheadline).foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
        .foregroundStyle(searchGraphite)
    }

    private struct QuickHit: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let destination: @MainActor () -> AnyView
    }

    private var quickHits: [QuickHit] {
        guard normalizedQuery.count >= 2 else { return [] }
        var hits = matchingUsers.prefix(5).map { profile in
            QuickHit(id: "user-\(profile.userID)", title: profile.resolvedName, subtitle: profile.usernameLabel, icon: "person.crop.circle",
                     destination: { AnyView(FriendProfileView(userID: profile.userID)) })
        }
        hits += matchingGroups.prefix(5).map { group in
            QuickHit(id: "club-\(group.id)", title: group.name, subtitle: tr("Club", "Klubb"), icon: "person.3",
                     destination: { AnyView(CommunityGroupDetailView(group: group)) })
        }
        hits += exerciseLibrary.search(query: cleanQuery).prefix(5).map { entry in
            QuickHit(id: "exercise-\(entry.id)", title: exerciseLibrary.localizedExerciseName(entry), subtitle: tr("Exercise", "Øvelse"), icon: "dumbbell",
                     destination: { AnyView(ExerciseDetailView(entry: entry, selectionTitle: nil, onSelect: nil)) })
        }
        hits += matchingRoutes.prefix(5).map { route in
            QuickHit(id: "route-\(route.id)", title: route.title, subtitle: tr("Route", "Rute"), icon: "map",
                     destination: { AnyView(ATHLTHGlobalRouteDetailView(route: route)) })
        }
        let catalog = WorkoutTemplateCatalogStore.shared
        hits += catalog.entries.filter { catalog.matchesSearch($0, normalizedNeedle: normalizedQuery) }.prefix(5).map { entry in
            QuickHit(id: "workout-\(entry.id)", title: entry.title, subtitle: entry.localizedCategoryTitle, icon: entry.systemImage,
                     destination: { AnyView(WorkoutTemplateDetailView(entry: entry)) })
        }
        hits += RunningWorkoutLibraryStore.builtInTemplates.filter { searchScore([$0.title]) < Int.max }.prefix(5).map { entry in
            QuickHit(id: "running-\(entry.id)", title: entry.title, subtitle: tr("Running", "Løping"), icon: "figure.run",
                     destination: { AnyView(RunningWorkoutDetailView(workout: entry, selectionTitle: nil, onSelect: nil, onStart: nil)) })
        }
        return Array(hits.sorted {
            let l = searchScore([$0.title]), r = searchScore([$1.title])
            return l == r ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : l < r
        }.prefix(5))
    }

    private var quickSearch: some View {
        VStack(alignment: .leading, spacing: 6) {
            premiumSearchField
            if !cleanQuery.isEmpty {
                if normalizedQuery.count < 2 {
                    Text(tr("At least two characters", "Minst to tegn")).font(.caption)
                } else {
                    let hits = quickHits
                    ForEach(hits) { hit in
                        Button {
                            searchFocused = false
                            quickSelection = hit
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: hit.icon).foregroundStyle(searchWarmAccent).frame(width: 21)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hit.title).font(.subheadline.weight(.medium)).lineLimit(2)
                                    Text(hit.subtitle).font(.caption2).foregroundStyle(ATHLTHTheme.mutedText).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption2).accessibilityHidden(true)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(searchGraphite)
                    }
                    if isSearchingRemote { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
                    else if hits.isEmpty { Text(tr("No quick results", "Ingen hurtigtreff")).font(.caption) }
                    Button(action: expandSearch) {
                        Label(tr("Full search", "Utvidet søk"), systemImage: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }.buttonStyle(.plain).foregroundStyle(ATHLTHTheme.accentDeep)
                }
            }
        }
        .foregroundStyle(ATHLTHTheme.mutedText)
    }

    @ViewBuilder
    private var searchResults: some View {
        let users = scope == .all || scope == .users ? matchingUsers : []
        let clubs = scope == .all || scope == .groups ? matchingGroups : []
        let events = scope == .all || scope == .events ? matchingEvents : []
        let challengeResults = scope == .all || scope == .challenges ? matchingChallenges : []
        let showLibrary = scope == .all || scope == .library
        let routeResults = showLibrary && libraryFilter.includesRoutes ? matchingRoutes : []
        if !users.isEmpty {
            resultSection(ATHLTHGlobalSearchScope.users.localizedTitle, count: users.count) {
                ForEach(users.prefix(scope == .all ? 5 : users.count)) { profile in
                    NavigationLink { FriendProfileView(userID: profile.userID) } label: { userRow(profile) }
                }
            }
        }
        if !clubs.isEmpty {
            resultSection(ATHLTHGlobalSearchScope.groups.localizedTitle, count: clubs.count) {
                ForEach(clubs.prefix(scope == .all ? 5 : clubs.count)) { group in
                    NavigationLink { CommunityGroupDetailView(group: group) } label: {
                        searchRow(icon: "person.3", tint: searchWarmAccent, title: group.name, subtitle: group.locationName)
                    }
                }
            }
        }
        if showLibrary {
            ATHLTHLibraryHubSearchResults(query: cleanQuery, onStartRunning: nil, filter: libraryFilter, hideEmpty: !users.isEmpty || !clubs.isEmpty || !events.isEmpty || !challengeResults.isEmpty || !routeResults.isEmpty)
            if !routeResults.isEmpty {
                resultSection(tr("Community routes", "Ruter fra fellesskapet"), count: routeResults.count) {
                    ForEach(routeResults.prefix(scope == .all ? 5 : routeResults.count)) { route in
                        NavigationLink { ATHLTHGlobalRouteDetailView(route: route) } label: {
                            searchRow(icon: "map", tint: searchWarmAccent, title: route.title, subtitle: routeSubtitle(route), route: route)
                        }
                    }
                }
            }
        }
        if !events.isEmpty {
            resultSection(ATHLTHGlobalSearchScope.events.localizedTitle, count: events.count) {
                ForEach(events.prefix(scope == .all ? 5 : events.count)) { event in
                    NavigationLink { CommunityEventDetailView(eventID: event.id) } label: {
                        searchRow(icon: "calendar", tint: searchWarmAccent, title: event.event.title, subtitle: event.event.meetingName)
                    }
                }
            }
        }
        if !challengeResults.isEmpty {
            resultSection(ATHLTHGlobalSearchScope.challenges.localizedTitle, count: challengeResults.count) {
                ForEach(challengeResults.prefix(scope == .all ? 5 : challengeResults.count)) { challenge in
                    NavigationLink { ChallengeDetailView(challengeID: challenge.id) } label: {
                        searchRow(icon: challenge.sport.systemImage, tint: searchWarmAccent, title: challenge.title, subtitle: challenge.sport.title)
                    }
                }
            }
        }
        if isSearchingRemote {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if !showLibrary && users.isEmpty && clubs.isEmpty && events.isEmpty && challengeResults.isEmpty {
            ContentUnavailableView(tr("No results", "Ingen treff"), systemImage: "magnifyingglass",
                                   description: Text(tr("Try another keyword or filter.", "Prøv et annet søkeord eller filter.")))
        }
    }

    private func resultSection<Content: View>(_ title: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(.title3, design: .serif).weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(count)").font(.caption.weight(.medium)).foregroundStyle(ATHLTHTheme.mutedText)
                if count > 5 && scope == .all {
                    Button(tr("See all", "Se alle")) {
                        if title == ATHLTHGlobalSearchScope.users.localizedTitle { scope = .users }
                        else if title == ATHLTHGlobalSearchScope.groups.localizedTitle { scope = .groups }
                        else if title == ATHLTHGlobalSearchScope.events.localizedTitle { scope = .events }
                        else if title == ATHLTHGlobalSearchScope.challenges.localizedTitle { scope = .challenges }
                        else { scope = .library; libraryFilter = .routes }
                    }.font(.caption.weight(.semibold))
                }
            }
            VStack(spacing: 0, content: content)
                .buttonStyle(.plain)
                .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 18))
        }
        .foregroundStyle(searchGraphite)
    }

    private func rememberSearch(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 2 else { return }
        recentSearches.removeAll { $0.caseInsensitiveCompare(value) == .orderedSame }
        recentSearches.insert(value, at: 0)
        recentSearches = Array(recentSearches.prefix(6))
    }

    private var matchingUsers: [SocialProfileCard] {
        var seen = Set<UUID>()

        return (social.visibleProfiles + social.discoverResults)
            .filter { profile in
                guard profile.userID != social.currentUserID,
                      seen.insert(profile.userID).inserted
                else {
                    return false
                }

                return searchScore([
                    profile.resolvedName,
                    profile.usernameLabel
                ]) < Int.max
            }
            .sorted { lhs, rhs in
                let lhsScore = searchScore([
                    lhs.resolvedName,
                    lhs.usernameLabel
                ])
                let rhsScore = searchScore([
                    rhs.resolvedName,
                    rhs.usernameLabel
                ])

                if lhsScore != rhsScore {
                    return lhsScore < rhsScore
                }

                return lhs.resolvedName.localizedCaseInsensitiveCompare(
                    rhs.resolvedName
                ) == .orderedAscending
            }
    }

    private func userRelationshipLabel(
        _ profile: SocialProfileCard
    ) -> String {
        if social.isFollowing(profile.userID) {
            return ATHLTHLocalization.format(
                english: "Following",
                norwegian: "Følger"
            )
        }

        if profile.isPrivateProfile {
            return ATHLTHLocalization.format(
                english: "Private",
                norwegian: "Privat"
            )
        }

        return ATHLTHLocalization.format(
            english: "User",
            norwegian: "Bruker"
        )
    }

    private var matchingGroups: [CommunityGroupRecord] {
        var seen = Set<UUID>()

        return (groups.groups + groups.searchResults)
            .filter {
                guard seen.insert($0.id).inserted else {
                    return false
                }

                return searchScore([
                    $0.name,
                    $0.locationName,
                    $0.summary
                ]) < Int.max
            }
            .sorted { lhs, rhs in
                let lhsScore = searchScore([
                    lhs.name,
                    lhs.locationName,
                    lhs.summary
                ])
                let rhsScore = searchScore([
                    rhs.name,
                    rhs.locationName,
                    rhs.summary
                ])

                if lhsScore != rhsScore {
                    return lhsScore < rhsScore
                }

                return lhs.name.localizedCaseInsensitiveCompare(
                    rhs.name
                ) == .orderedAscending
            }
    }

    private var matchingRoutes: [CommunityRouteRecord] {
        var seen = Set<UUID>()

        return (routes.routes + routes.searchResults)
            .filter {
                guard seen.insert($0.id).inserted else {
                    return false
                }

                return searchScore([
                    $0.title,
                    $0.startName ?? "",
                    $0.endName ?? ""
                ]) < Int.max
            }
            .sorted { lhs, rhs in
                let lhsScore = searchScore([
                    lhs.title,
                    lhs.startName ?? "",
                    lhs.endName ?? ""
                ])
                let rhsScore = searchScore([
                    rhs.title,
                    rhs.startName ?? "",
                    rhs.endName ?? ""
                ])

                if lhsScore != rhsScore {
                    return lhsScore < rhsScore
                }

                if let nearbyLocation {
                    let lhsDistance = CLLocation(
                        latitude: lhs.centerLatitude,
                        longitude: lhs.centerLongitude
                    )
                    .distance(from: nearbyLocation)

                    let rhsDistance = CLLocation(
                        latitude: rhs.centerLatitude,
                        longitude: rhs.centerLongitude
                    )
                    .distance(from: nearbyLocation)

                    if abs(lhsDistance - rhsDistance) > 1 {
                        return lhsDistance < rhsDistance
                    }
                }

                return lhs.title.localizedCaseInsensitiveCompare(
                    rhs.title
                ) == .orderedAscending
            }
    }

    private var matchingEvents: [CommunityEventItem] {
        var seen = Set<UUID>()

        return (community.upcomingEvents + community.searchResults)
            .filter {
                guard seen.insert($0.id).inserted else {
                    return false
                }

                return searchScore([
                    $0.event.title,
                    $0.event.summary,
                    $0.event.meetingName,
                    $0.event.meetingDetails ?? "",
                    $0.event.routeTitle ?? "",
                    $0.event.activityType.title
                ]) < Int.max
            }
            .sorted { lhs, rhs in
                let lhsScore = searchScore([
                    lhs.event.title,
                    lhs.event.summary,
                    lhs.event.meetingName,
                    lhs.event.meetingDetails ?? "",
                    lhs.event.routeTitle ?? "",
                    lhs.event.activityType.title
                ])
                let rhsScore = searchScore([
                    rhs.event.title,
                    rhs.event.summary,
                    rhs.event.meetingName,
                    rhs.event.meetingDetails ?? "",
                    rhs.event.routeTitle ?? "",
                    rhs.event.activityType.title
                ])

                if lhsScore != rhsScore {
                    return lhsScore < rhsScore
                }

                return lhs.event.startsAt < rhs.event.startsAt
            }
    }

    private var matchingChallenges: [ATHLTHChallenge] {
        var seen = Set<UUID>()

        return (
            challenges.visibleChallenges +
            social.challengeSearchResults
        )
        .filter {
            guard seen.insert($0.id).inserted else {
                return false
            }

            return searchScore([
                $0.title,
                $0.sport.title
            ]) < Int.max
        }
        .sorted { lhs, rhs in
            let lhsScore = searchScore([
                lhs.title,
                lhs.sport.title
            ])
            let rhsScore = searchScore([
                rhs.title,
                rhs.sport.title
            ])

            if lhsScore != rhsScore {
                return lhsScore < rhsScore
            }

            return lhs.title.localizedCaseInsensitiveCompare(
                rhs.title
            ) == .orderedAscending
        }
    }

    private func searchKey(_ value: String) -> String {
        value
            .folding(
                options: [
                    .caseInsensitive,
                    .diacriticInsensitive,
                    .widthInsensitive
                ],
                locale: .current
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(
                of: #"\s+"#,
                with: " ",
                options: .regularExpression
            )
    }

    private func searchScore(_ values: [String]) -> Int {
        let needle = normalizedQuery
        guard needle.count >= 2 else { return Int.max }

        var best = Int.max

        for value in values {
            let candidate = searchKey(value)
            guard !candidate.isEmpty else { continue }

            if candidate == needle {
                best = min(best, 0)
                continue
            }

            if candidate.hasPrefix(needle) {
                best = min(best, 1)
                continue
            }

            if candidate
                .split(separator: " ")
                .contains(where: {
                    $0.hasPrefix(Substring(needle))
                }) {
                best = min(best, 2)
                continue
            }

            if candidate.contains(needle) {
                best = min(best, 3)
            }
        }

        return best
    }

    @MainActor
    private func refreshRemoteSearch() async {
        let requestedQuery = cleanQuery
        let requestedScope = scope
        let requestID = remoteSearchTaskID

        guard requestedQuery.count >= 2 else {
            isSearchingRemote = false
            return
        }

        do {
            try await Task.sleep(
                nanoseconds: 300_000_000
            )
        } catch {
            return
        }

        guard !Task.isCancelled else { return }

        isSearchingRemote = true
        let searchOwner = social.currentUserID

        switch requestedScope {
        case .all:
            if embeddedInSideMenu {
                async let people: Void = social.search(requestedQuery)
                async let clubs: Void = groups.search(requestedQuery)
                async let routeResults: Void = routes.search(requestedQuery)
                _ = await (people, clubs, routeResults)
                break
            }
            async let peopleSearch: Void =
                social.search(requestedQuery)
            async let routeSearch: Void =
                routes.search(requestedQuery)
            async let groupSearch: Void =
                groups.search(requestedQuery)
            async let eventSearch: Void =
                community.search(requestedQuery)
            async let challengeSearch: Void =
                social.searchChallenges(requestedQuery)

            _ = await (
                peopleSearch,
                routeSearch,
                groupSearch,
                eventSearch,
                challengeSearch
            )

            if let searchOwner, social.currentUserID == searchOwner, !Task.isCancelled {
                challenges.mergeRemoteChallenges(social.challengeSearchResults, owner: searchOwner)
            }

        case .users:
            await social.search(requestedQuery)

        case .library:
            if libraryFilter.includesRoutes { await routes.search(requestedQuery) }
        case .exercises:
            // Use the locally indexed exercise library, not a social API.
            break

        case .routes:
            await routes.search(requestedQuery)

        case .groups:
            await groups.search(requestedQuery)

        case .events:
            await community.search(requestedQuery)

        case .challenges:
            await social.searchChallenges(requestedQuery)
            if let searchOwner, social.currentUserID == searchOwner, !Task.isCancelled {
                challenges.mergeRemoteChallenges(social.challengeSearchResults, owner: searchOwner)
            }
        }

        guard !Task.isCancelled else { return }

        if cleanQuery.caseInsensitiveCompare(
            requestedQuery
        ) == .orderedSame,
           scope == requestedScope, remoteSearchTaskID == requestID {
            isSearchingRemote = false
        }
    }

    private func userRow(
        _ profile: SocialProfileCard
    ) -> some View {
        HStack(spacing: 12) {
            SocialAvatar(profile: profile, size: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.resolvedName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)

                Text(profile.usernameLabel)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }

            Spacer()

            Text(userRelationshipLabel(profile))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)

            Image(systemName: "chevron.right")
                .font(.caption2.bold())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 62)
    }

    private func searchRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        route: CommunityRouteRecord? = nil
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(
                    tint.opacity(0.09),
                    in: RoundedRectangle(cornerRadius: 12)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(1)

                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(ATHLTHTheme.mutedText).lineLimit(2)
                }

                if let route {
                    routeTravelTimes(route)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption2.bold())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: route == nil ? 62 : 83)
        .onAppear {
            if let route {
                routeCities.enqueue(route)
            }
        }
    }

    @ViewBuilder
    private func routeTravelTimes(_ route: CommunityRouteRecord) -> some View {
        let walk = ATHLTHSearchRoutePresentation.estimatedMinutes(
            distanceKilometers: route.distanceKilometers,
            ascentMeters: route.elevationGainMeters,
            walking: true
        )
        let run = ATHLTHSearchRoutePresentation.estimatedMinutes(
            distanceKilometers: route.distanceKilometers,
            ascentMeters: route.elevationGainMeters,
            walking: false
        )
        if let walk, let run {
            HStack(spacing: 11) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Walk approx.", norwegian: "Gå ca."
                    ) + " " + ATHLTHSearchRoutePresentation.localizedDuration(
                        walk, norwegian: ATHLTHLocalization.isNorwegian
                    ),
                    systemImage: "figure.walk"
                )
                Label(
                    ATHLTHLocalization.choose(
                        english: "Run approx.", norwegian: "Løp ca."
                    ) + " " + ATHLTHSearchRoutePresentation.localizedDuration(
                        run, norwegian: ATHLTHLocalization.isNorwegian
                    ),
                    systemImage: "figure.run"
                )
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(ATHLTHTheme.accentDeep)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityLabel(
                ATHLTHLocalization.choose(
                    english: "Estimated times based on typical walking and running speed",
                    norwegian: "Anslåtte tider basert på vanlig gå- og løpefart"
                )
            )
        }
    }

    private func routeSubtitle(
        _ route: CommunityRouteRecord
    ) -> String {
        var parts = [
            ATHLTHSearchRoutePresentation.distance(
                route.distanceKilometers,
                norwegian: ATHLTHLocalization.isNorwegian
            )
        ]

        if let city = routeCities.cityNames[route.id] {
            parts.append(city)
        }

        if let elevation = route.elevationGainMeters {
            parts.append("\(Int(elevation.rounded())) m ↑")
        }

        if let start = route.startName, !start.isEmpty {
            parts.append(start)
        }

        return parts.joined(separator: " · ")
    }

}

struct ATHLTHGlobalRouteDetailView: View {
    let route: CommunityRouteRecord

    private var region: MKCoordinateRegion {
        let coordinates = route.coordinates.map(\.coordinate)

        guard !coordinates.isEmpty else {
            return MKCoordinateRegion(
                center: route.centerCoordinate,
                span: MKCoordinateSpan(
                    latitudeDelta: 0.05,
                    longitudeDelta: 0.05
                )
            )
        }

        let minLat = coordinates.map(\.latitude).min() ?? route.centerLatitude
        let maxLat = coordinates.map(\.latitude).max() ?? route.centerLatitude
        let minLon = coordinates.map(\.longitude).min() ?? route.centerLongitude
        let maxLon = coordinates.map(\.longitude).max() ?? route.centerLongitude

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLon + maxLon) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.35, 0.015),
                longitudeDelta: max((maxLon - minLon) * 1.35, 0.015)
            )
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Map(initialPosition: .region(region)) {
                    if !route.coordinates.isEmpty {
                        MapPolyline(
                            coordinates: route.coordinates.map(\.coordinate)
                        )
                        .stroke(
                            ATHLTHTheme.vitality,
                            style: StrokeStyle(
                                lineWidth: 5,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                    }
                }
                .frame(height: 280)
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: 24,
                        style: .continuous
                    )
                )

                ATHLTHCard {
                    Text(route.title)
                        .font(.title2.weight(.bold))

                    HStack(spacing: 18) {
                        routeMetric(
                            title: "Distance",
                            value: String(
                                format: "%.1f km",
                                route.distanceKilometers
                            )
                        )

                        if let elevation = route.elevationGainMeters {
                            routeMetric(
                                title: "Elevation",
                                value: "\(Int(elevation.rounded())) m"
                            )
                        }
                    }
                    .padding(.top, 8)

                    if let start = route.startName, !start.isEmpty {
                        Label(start, systemImage: "location.fill")
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .padding(.top, 10)
                    }
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHPremiumCanvas())
        .navigationTitle("Route")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func routeMetric(
        title: String,
        value: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline)
            Text(title)
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
        }
    }
}
