import SwiftUI

/// Choose the course for a Ghost Race. The latest routes are one tap away.
struct ATHLTHSoloGhostRoutePicker: View {
    let onCreate: () -> Void
    @EnvironmentObject private var session: AppSessionStore
    @State private var usable: [TrainingRoute] = []
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        ATHLTHGhostRacePage(
            title: tr("Choose route", "Velg rute"),
            subtitle: tr("The ghost runs the same course as you.", "Ghosten løper samme løype som deg."),
            art: .route
        ) {
            VStack(alignment: .leading, spacing: 24) {
                if !usable.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ATHLTHGhostSectionTitle(title: tr("Your latest routes", "Dine siste ruter"))
                        ForEach(usable.prefix(3)) { route in
                            NavigationLink {
                                RouteDetailView(route: route, ghostCompetitionSetup: true)
                            } label: {
                                ATHLTHGhostRouteRow(route: route)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    ATHLTHGhostSectionTitle(title: tr("Find a course", "Finn en løype"))
                    let columns = Array(repeating: GridItem(.flexible(), spacing: 10),
                                        count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
                    LazyVGrid(columns: columns, spacing: 10) {
                        NavigationLink {
                            ATHLTHSoloGhostSavedRoutesView(ownOnly: false)
                        } label: {
                            tile(tr("Saved routes", "Lagrede ruter"), count(usable.count), "bookmark")
                        }
                        NavigationLink {
                            ATHLTHSoloGhostSavedRoutesView(ownOnly: true)
                        } label: {
                            tile(tr("My routes", "Mine ruter"),
                                 count(usable.filter { $0.ownerID == session.profile.userID }.count), "person.crop.circle")
                        }
                        NavigationLink {
                            RouteLibraryListView(source: .database, ghostCompetitionSetup: true)
                        } label: {
                            tile(tr("Explore", "Utforsk"), tr("Public routes", "Offentlige ruter"), "globe.europe.africa")
                        }
                        Button(action: onCreate) {
                            tile(tr("New route", "Ny rute"), tr("Draw your own", "Tegn din egen"), "plus")
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        // Measuring every route is only needed when the library changes.
        .onChange(of: session.libraryRoutes.map { [$0.id.uuidString, $0.title] }, initial: true) { _, _ in
            usable = session.libraryRoutes
                .filter { GhostTargetRouteEligibility.isUsable($0) }
                .sorted { $0.createdAt > $1.createdAt }
        }
    }

    private func count(_ number: Int) -> String {
        switch number {
        case 0: return tr("None yet", "Ingen ennå")
        case 1: return tr("1 route", "1 rute")
        default: return "\(number) " + tr("routes", "ruter")
        }
    }

    private func tile(_ title: String, _ detail: String, _ icon: String) -> some View {
        ATHLTHUnifiedCard(compact: true) {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: icon)
                    .font(.headline)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 40, height: 40)
                    .background(ATHLTHTrainDesign.bronze.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.bottom, 9)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            .multilineTextAlignment(.leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ATHLTHGhostRouteRow: View {
    let route: TrainingRoute

    private var facts: String {
        [ATHLTHMetricText.kilometers(route.distanceKilometers), RouteCardPresentation.climb(route.elevationGainMeters)]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    var body: some View {
        ATHLTHUnifiedCard(compact: true) {
            HStack(spacing: 14) {
                RouteMapSnapshotThumbnail(route: route, height: 78)
                    .frame(width: 96, height: 78)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(route.title)
                        .font(.headline)
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(2)
                    Text(facts)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ATHLTHSoloGhostSavedRoutesView: View {
    @EnvironmentObject private var session: AppSessionStore
    let ownOnly: Bool
    @State private var query = ""
    @State private var usable: [TrainingRoute] = []

    private var routes: [TrainingRoute] {
        query.isEmpty ? usable : usable.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if routes.isEmpty {
                    if query.isEmpty {
                        ContentUnavailableView(
                            ATHLTHLocalization.choose(english: "No routes here yet", norwegian: "Ingen ruter her ennå"),
                            systemImage: "map",
                            description: Text(ATHLTHLocalization.choose(
                                english: "Save a route or draw a new one. It must be at least 200 metres long.",
                                norwegian: "Lagre en rute eller tegn en ny. Den må være minst 200 meter lang.")))
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }
                ForEach(routes) { route in
                    NavigationLink {
                        RouteDetailView(route: route, ghostCompetitionSetup: true)
                    } label: {
                        ATHLTHGhostRouteRow(route: route)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .searchable(text: $query, prompt: ATHLTHLocalization.choose(english: "Search routes", norwegian: "Søk etter rute"))
        .navigationTitle(ownOnly
            ? ATHLTHLocalization.choose(english: "My routes", norwegian: "Mine ruter")
            : ATHLTHLocalization.choose(english: "Saved routes", norwegian: "Lagrede ruter"))
        .navigationBarTitleDisplayMode(.inline)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .onChange(of: session.libraryRoutes.map { [$0.id.uuidString, $0.title] }, initial: true) { _, _ in
            usable = session.libraryRoutes
                .filter { GhostTargetRouteEligibility.isUsable($0) && (!ownOnly || $0.ownerID == session.profile.userID) }
                .sorted { $0.createdAt > $1.createdAt }
        }
    }
}
