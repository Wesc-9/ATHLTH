import SwiftUI

/// Keep a comfortably sized iPhone drawer without swallowing the Home screen.
/// A slightly wider canvas avoids cramped text and utility buttons, while
/// VoiceOver/Dynamic Type gets additional room for longer localized labels.
enum ATHLTHSideMenuLayoutPolicy {
    static func width(
        for viewportWidth: CGFloat,
        accessibilitySize: Bool = false
    ) -> CGFloat {
        guard viewportWidth > 0 else { return 0 }
        let ratio: CGFloat = accessibilitySize ? 0.78 : 0.60
        let maximum: CGFloat = accessibilitySize ? 350 : 280
        return min(viewportWidth * ratio, maximum)
    }

    /// Home-indicator clearance. An open keyboard can report a much larger
    /// bottom inset, which must never lift the footer.
    static func footerInset(for bottomSafeArea: CGFloat) -> CGFloat {
        min(max(bottomSafeArea, 20), 34) + 4
    }

    static func shouldDismiss(translation: CGSize) -> Bool {
        translation.width <= -60 &&
            abs(translation.height) <= abs(translation.width) * 0.65
    }

    /// Horizontal drags follow the finger; ordinary vertical menu scrolling does not.
    static func interactiveOffset(for translation: CGSize) -> CGFloat {
        guard translation.width < 0,
              abs(translation.height) <= abs(translation.width) * 0.65
        else { return 0 }
        return translation.width
    }
}

/// Single badge calculation shared by the root app indicator and the side menu.
/// A challenge invitation imported into Notifications must not be counted twice.
enum ATHLTHSideMenuBadgePolicy {
    static func counts(
        messageUnread: Int,
        messageRequests: Int,
        backendChallengeInvites: Int,
        importedChallengeInvites: Int,
        notificationUnread: Int,
        pendingWorkoutImports: Int
    ) -> (inbox: Int, notifications: Int, total: Int) {
        let uncovered = max(backendChallengeInvites - importedChallengeInvites, 0)
        let inbox = max(0, messageUnread + messageRequests + uncovered)
        let alerts = max(0, notificationUnread + pendingWorkoutImports)
        return (inbox, alerts, inbox + alerts)
    }

    @MainActor
    static func counts(
        messaging: MessagingStore,
        social: SocialStore,
        notificationStore: ATHLTHNotificationStore,
        health: HealthKitManager
    ) -> (inbox: Int, notifications: Int, total: Int) {
        let backendInvites = social.inboxEvents.filter {
            $0.kind.lowercased() == "challenge_invite" && $0.readAt == nil
        }.count
        let importedInvites = notificationStore.notificationCenterItems.filter {
            $0.isUnread && $0.socialEventKind?.lowercased() == "challenge_invite"
        }.count
        return counts(
            messageUnread: messaging.unreadCount,
            messageRequests: messaging.messageRequestCount,
            backendChallengeInvites: backendInvites,
            importedChallengeInvites: importedInvites,
            notificationUnread: notificationStore.notificationCenterUnreadCount,
            pendingWorkoutImports: health.pendingWorkoutImportCount
        )
    }
}

/// Ready-made counts, so the drawer never observes the message, social or
/// health stores and stays still while they update in the background.
struct ATHLTHSideMenuBadges: Equatable {
    var inbox = 0
    var notifications = 0
}

/// One palette for the phone drawer and native iPad Studio sidebar.
enum ATHLTHSidebarPalette {
    static var canvas: Color {
        ATHLTHAppearance.current == .midnightNavy
            ? Color(red: 0.961, green: 0.969, blue: 0.980)
            : Color(red: 0.985, green: 0.979, blue: 0.965)
    }
    static var ink: Color {
        ATHLTHAppearance.current == .midnightNavy
            ? ATHLTHTheme.primaryText : Color(red: 0.19, green: 0.18, blue: 0.16)
    }
    static var gold: Color {
        ATHLTHAppearance.current == .midnightNavy
            ? ATHLTHTheme.planGoldInk : Color(red: 0.69, green: 0.54, blue: 0.32)
    }
    static var muted: Color {
        ATHLTHAppearance.current == .midnightNavy ? ATHLTHTheme.mutedText : ATHLTHTrainDesign.secondary
    }
    static var selectedSurface: Color {
        ATHLTHAppearance.current == .midnightNavy ? ATHLTHTheme.planPaleGold : .white
    }
}

/// Subtle touch feedback with no permanent colored tiles around each item.
struct ATHLTHSideMenuPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 13)
                    .fill(configuration.isPressed
                        ? ATHLTHTheme.premiumGoldSoft.opacity(0.72)
                        : Color.clear)
            )
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Compact shortcuts, never copies of ATHLTH's canonical feature screens.
/// The backdrop and presentation animation are owned by ProductRootTabView.
struct ATHLTHSideMenuView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var rowTextSize: CGFloat = 15.5
    @GestureState private var closingDragX: CGFloat = 0

    @State private var showingPersonalRows = false

    let selectedTab: Int
    let badges: ATHLTHSideMenuBadges
    let displayName: String
    let avatarURL: URL?
    let accountID: UUID?
    let onSelect: (ATHLTHSideMenuDestination) -> Void
    let onDismiss: () -> Void
    var onExpandSearch: (String) -> Void = { _ in }
    var onOpenWorkoutStatus: () -> Void = {}
    var onReturnToStrength: () -> Void = {}
    var onContinueDraft: () -> Void = {}

    @AppStorage(ATHLTHAppearance.storageKey) private var appearanceTheme = ATHLTHAppearance.defaultTheme.rawValue
    private var menuSurface: Color { ATHLTHSidebarPalette.canvas }
    private var menuInk: Color { ATHLTHSidebarPalette.ink }
    private var menuMuted: Color { ATHLTHSidebarPalette.muted }
    private var menuBronze: Color { ATHLTHSidebarPalette.gold }

    var body: some View {
        let _ = appearanceTheme
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.horizontal, 18)
                    .padding(.top, max(geometry.safeAreaInsets.top, 48) + 4)
                    .padding(.bottom, 10)

                // Keep search anchored above the independently scrolling menu.
                // Typing and expanding quick results must never scroll the field
                // out of view or push the profile/settings footer over the menu.
                ATHLTHGlobalSearchView(
                    embeddedInSideMenu: true,
                    onExpand: onExpandSearch
                )
                .padding(.horizontal, 11)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ATHLTHSideMenuResumeRow(
                            accountID: accountID,
                            onReturnToStrength: onReturnToStrength,
                            onOpenWorkoutStatus: onOpenWorkoutStatus,
                            onContinueDraft: onContinueDraft,
                            onDismiss: onDismiss
                        )
                        ForEach(ATHLTHSideMenuDestination.phoneUtilityRows.filter { $0 != .search }) { destination in
                            staticRow(destination)
                        }
                        if let accountID {
                            ATHLTHSideMenuDailyForm(accountID: accountID, textSize: rowTextSize)
                        }
                        Divider().padding(.vertical, 12).padding(.horizontal, 7)
                        ForEach(ATHLTHSideMenuDestination.phonePrimaryRows) { destination in
                            staticRow(destination)
                            if destination == .trainingLibrary { personalContent }
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)

                Divider().padding(.horizontal, 18)
                footer
                    .padding(.horizontal, 13)
                    .padding(.top, 11)
                    .padding(.bottom, ATHLTHSideMenuLayoutPolicy.footerInset(for: geometry.safeAreaInsets.bottom))
            }
            .frame(
                width: ATHLTHSideMenuLayoutPolicy.width(
                    for: geometry.size.width,
                    accessibilitySize: dynamicTypeSize.isAccessibilitySize
                ),
                height: geometry.size.height,
                // The logo and search field stay put when results appear.
                alignment: .top
            )
            .background(menuSurface.ignoresSafeArea(edges: .vertical))
            .shadow(color: .black.opacity(0.09), radius: 18, x: 5, y: 0)
            .offset(x: reduceMotion ? 0 : closingDragX)
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .updating($closingDragX) { value, state, _ in
                        guard !reduceMotion else { return }
                        state = ATHLTHSideMenuLayoutPolicy.interactiveOffset(
                            for: value.translation
                        )
                    }
                    .onEnded { value in
                        if ATHLTHSideMenuLayoutPolicy.shouldDismiss(
                            translation: value.translation
                        ) {
                            onDismiss()
                        }
                    }
            )
            .accessibilityIdentifier("athlth-side-menu-drawer")
        }
        // Includes the keyboard: the drawer keeps its full height while typing,
        // so the logo and search field never move.
        .ignoresSafeArea(.all, edges: .vertical)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 6) {
            // Pre-rendered from the approved ATHLTHOfficialBrandMaster artwork,
            // so no image filters run while the drawer slides in.
            VStack(spacing: 3) {
                Image("ATHLTHSideMenuMark")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: 44, height: 34)
                    .foregroundStyle(menuInk)
                    .accessibilityHidden(true)
                Text("ATHLTH")
                    .font(.system(size: 12, weight: .medium))
                    .tracking(3.2)
                    .fixedSize()
                    .foregroundStyle(menuInk)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("ATHLTH")
            .accessibilityIdentifier("athlth-side-menu-official-brand")

            Spacer(minLength: 0)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(menuInk)
                    .frame(width: 38, height: 38)
                    .background(menuBronze.opacity(0.075), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Close navigation menu",
                norwegian: "Lukk sidemenyen"
            ))
        }
    }

    private var rowHeight: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 74 : 51
    }

    private func menuIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 18, weight: .regular))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(menuBronze)
            .frame(width: 24, height: 26)
            .accessibilityHidden(true)
    }

    private func menuLabel(english: String, norwegian: String) -> some View {
        Text(ATHLTHLocalization.choose(english: english, norwegian: norwegian))
            .font(.system(size: rowTextSize, weight: .medium))
            .foregroundStyle(menuInk)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
    }

    private func staticRow(_ destination: ATHLTHSideMenuDestination) -> some View {
        let item: (english: String, norwegian: String, icon: String, identifier: String)
        switch destination {
        case .search: item = ("Search", "Søk", "magnifyingglass", "search")
        case .notifications: item = ("Notifications", "Varsler", "bell", "notifications")
        case .inbox: item = ("Messages", "Meldinger", "bubble.left.and.bubble.right", "inbox")
        case .trainNow: item = ("Train now", "Tren nå", "play.circle", "train-now")
        case .trainingLibrary: item = ("Library", "Bibliotek", "books.vertical", "training-library-open")
        case .trainTogether: item = ("Train Together", "Tren sammen", "person.2", "train-together")
        case .community: item = ("Community", "Fellesskap", "person.3.fill", "community")
        case .clubs: item = ("Club", "Klubb", "person.3", "clubs")
        case .arena: item = ("Competition", "Konkurranse", "trophy", "competition")
        case .myWorkouts: item = ("My workouts", "Mine økter", "list.bullet.rectangle", "my-workouts")
        case .myTrainingPlans: item = ("My plans", "Mine planer", "calendar", "my-plans")
        case .myRoutes: item = ("My routes", "Mine ruter", "map", "my-routes")
        case .myExercises: item = ("My exercises", "Mine øvelser", "dumbbell", "my-exercises")
        case .ghostRace: item = ("Ghost Race", "Ghost Race", "flag.checkered", "ghost-race")
        default: item = ("", "", "circle", destination.rawValue)
        }
        let count = destination == .notifications ? badges.notifications :
            destination == .inbox ? badges.inbox : 0
        let selected = destination == .trainNow && selectedTab == 1
        let title = ATHLTHLocalization.choose(english: item.english, norwegian: item.norwegian)
        return Button { onSelect(destination) } label: {
            HStack(spacing: 12) {
                Image(systemName: item.icon)
                    .font(.system(size: 17, weight: .regular))
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: rowTextSize, weight: selected ? .semibold : .regular))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if count > 0 {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(menuInk)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(menuBronze.opacity(0.14), in: Capsule())
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(selected ? menuInk : menuInk.opacity(0.78))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: dynamicTypeSize.isAccessibilitySize ? 64 : 46, alignment: .leading)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 11).fill(ATHLTHSidebarPalette.selectedSurface)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ATHLTHSideMenuPressStyle())
        .accessibilityLabel(count > 0 ? "\(title), \(count)" : title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("athlth-side-menu-" + item.identifier)
    }

    /// Collapsed by default, keeping the shared and social entries in view.
    @ViewBuilder
    private var personalContent: some View {
        let title = ATHLTHLocalization.choose(english: "My content", norwegian: "Mitt innhold")
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showingPersonalRows.toggle() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder")
                    .font(.system(size: 17, weight: .regular))
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: rowTextSize))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .medium))
                    .rotationEffect(.degrees(showingPersonalRows ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(menuInk.opacity(0.78))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: dynamicTypeSize.isAccessibilitySize ? 64 : 46, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(ATHLTHSideMenuPressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(showingPersonalRows
            ? ATHLTHLocalization.choose(english: "Expanded", norwegian: "Utvidet")
            : ATHLTHLocalization.choose(english: "Collapsed", norwegian: "Lukket"))
        .accessibilityIdentifier("athlth-side-menu-my-content")
        if showingPersonalRows {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(ATHLTHSideMenuDestination.phonePersonalRows) { staticRow($0) }
            }
            .padding(.leading, 18)
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private var profileImage: some View {
        Group {
            if let avatarURL {
                ATHLTHStorageImage(url: avatarURL, maxPixelSize: 160) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        profilePlaceholder
                    }
                }
            } else {
                profilePlaceholder
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(Circle())
    }

    private var profilePlaceholder: some View {
        Circle()
            .fill(ATHLTHTheme.premiumGoldSoft)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(menuBronze)
            }
    }

    private var footer: some View {
        VStack(spacing: 9) {
            Button { onSelect(.settings) } label: {
                HStack(spacing: 0) {
                    HStack(spacing: 11) {
                        menuIcon("gearshape")
                        menuLabel(english: "Settings", norwegian: "Innstillinger")
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(menuMuted.opacity(0.82))
                        .frame(width: 44, height: rowHeight)
                        .accessibilityHidden(true)
                }
                .padding(.leading, 8)
                .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(ATHLTHSideMenuPressStyle())
            .accessibilityIdentifier("athlth-side-menu-settings")

            Button { onSelect(.profile) } label: {
                HStack(spacing: 8) {
                    profileImage
                    Text(displayName.isEmpty ? "ATHLTH" : displayName)
                        .font(.system(size: rowTextSize, weight: .semibold))
                        .foregroundStyle(menuInk)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.88)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(menuBronze)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(ATHLTHSideMenuPressStyle())
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Open my ATHLTH profile",
                norwegian: "Åpne ATHLTH-profilen min"
            ))
            .accessibilityIdentifier("athlth-side-menu-profile")
        }
    }
}
