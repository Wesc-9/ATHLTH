import SwiftUI

/// Full-size Studio destinations for secondary iPad sidebar items.
/// Profile and Competition use the detail column like Clubs.
/// Only Messages keeps its independent docked inspector.
struct ATHLTHiPadSidebarPageView: View {
    let destination: ATHLTHSideMenuDestination
    let onBack: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(ATHLTHAppearance.storageKey) private var appearanceTheme = ATHLTHAppearance.champagne.rawValue
    private var ink: Color { ATHLTHStudioStyle.ink }
    private var gold: Color { ATHLTHStudioStyle.gold }
    private var canvas: Color { ATHLTHStudioStyle.canvas }

    var body: some View {
        let _ = appearanceTheme
        Group {
            if destination == .profile {
                // The profile hero fills the detail column without a
                // redundant "Back to Studio" overlay. Navigation remains
                // available through the persistent Studio sidebar.
                destinationContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(.container, edges: .top)
            } else {
                VStack(spacing: 0) {
                    let headerLayout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 15))
                    headerLayout {
                        Button(action: onBack) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Back to Studio",
                                    norwegian: "Tilbake til Studio"
                                ),
                                systemImage: "chevron.left"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink)
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)

                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }

                        Label(title, systemImage: symbol)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(gold)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .padding(.horizontal, 22)
                    // The native Studio toolbar already provides the top
                    // inset. Keep a full 44pt tap target, but remove the
                    // redundant vertical padding so both Back and the
                    // destination title sit one step higher on every page.
                    .background(ATHLTHStudioStyle.paper)

                    Rectangle()
                        .fill(ATHLTHStudioStyle.outline.opacity(0.55))
                        .frame(height: 1)

                    destinationContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(canvas.ignoresSafeArea())
        .accessibilityIdentifier(
            "athlth-ipad-sidebar-page-\(destination.rawValue)"
        )
    }

    var title: String {
        switch destination {
        case .search:
            return ATHLTHLocalization.choose(english: "Search", norwegian: "Søk")
        case .notifications:
            return ATHLTHLocalization.choose(
                english: "Notifications", norwegian: "Varsler"
            )
        case .trainTogether:
            return ATHLTHLocalization.choose(
                english: "Train Together", norwegian: "Tren sammen"
            )
        case .arena:
            return ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse")
        case .ghostRace:
            return "Ghost Race"
        case .profile:
            return ATHLTHLocalization.choose(
                english: "Profile", norwegian: "Profil"
            )
        case .clubs:
            return ATHLTHLocalization.choose(
                english: "Clubs", norwegian: "Klubber"
            )
        default:
            return "ATHLTH"
        }
    }

    private var symbol: String {
        switch destination {
        case .search: "magnifyingglass"
        case .notifications: "bell"
        case .trainTogether: "person.2"
        case .arena: "trophy"
        case .ghostRace: "flag.checkered"
        case .profile: "person.crop.circle"
        case .clubs: "person.3"
        default: "square.grid.2x2"
        }
    }

    @ViewBuilder
    private var destinationContent: some View {
        switch destination {
        case .search:
            ATHLTHGlobalSearchView()
        case .notifications:
            ATHLTHNotificationCenterView()
        case .trainTogether:
            TrainTogetherMarketplaceView()
        case .arena:
            ATHLTHCompetitionEntryView(usesStudioHubLayout: true)
        case .ghostRace:
            ATHLTHCompetitionEntryView(openGhostInitially: true)
        case .profile:
            ATHLTHProfileView()
        case .clubs:
            ATHLTHClubsHubView()
        default:
            ContentUnavailableView(
                ATHLTHLocalization.choose(
                    english: "Select a Studio section",
                    norwegian: "Velg en Studio-side"
                ),
                systemImage: "square.grid.2x2"
            )
        }
    }
}
