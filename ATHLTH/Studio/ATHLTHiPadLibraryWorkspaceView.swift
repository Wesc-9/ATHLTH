import SwiftUI

/// Library navigation is part of the iPad detail column, never presented
/// through Train's full-screen/modal shell. All category views below are the
/// existing shared views, so saved content, favorites and offline data remain
/// on their original stores.
enum ATHLTHStudioLibraryPage: String, CaseIterable, Identifiable, Hashable {
    case overview
    case exercises
    case workouts
    case trainingPlans
    case routes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview:
            return ATHLTHLocalization.choose(
                english: "Training library", norwegian: "Treningsbibliotek"
            )
        case .exercises:
            return ATHLTHLocalization.choose(
                english: "Exercises", norwegian: "Øvelser"
            )
        case .workouts:
            return ATHLTHLocalization.choose(
                english: "Workouts", norwegian: "Treningsøkter"
            )
        case .trainingPlans:
            return ATHLTHLocalization.choose(
                english: "Training plans", norwegian: "Treningsplaner"
            )
        case .routes:
            return ATHLTHLocalization.choose(
                english: "Routes", norwegian: "Ruter"
            )
        }
    }

    var symbol: String {
        switch self {
        case .overview: "books.vertical"
        case .exercises: "dumbbell"
        case .workouts: "figure.run"
        case .trainingPlans: "calendar"
        case .routes: "map"
        }
    }

    /// Reuse the bundled ATHLTH editorial photography; no network image
    /// request is needed when opening the library offline.
    var artwork: String? {
        switch self {
        case .overview: nil
        case .exercises: "StrengthFeedGym"
        case .workouts: "ATHLTHTrackIntervals"
        case .trainingPlans: "PlanScheduleHero"
        case .routes: "ATHLTHTrailEndurance"
        }
    }

    var detail: String {
        switch self {
        case .overview:
            return ATHLTHLocalization.choose(
                english: "Everything for training, in one place.",
                norwegian: "Alt du trenger til treningen, samlet."
            )
        case .exercises:
            return ATHLTHLocalization.choose(
                english: "ATHLTH and your own exercises, with shared filters.",
                norwegian: "ATHLTH-øvelser og egne øvelser med felles filtre."
            )
        case .workouts:
            return ATHLTHLocalization.choose(
                english: "Discover workouts or open your saved sessions.",
                norwegian: "Finn nye økter eller åpne dine lagrede økter."
            )
        case .trainingPlans:
            return ATHLTHLocalization.choose(
                english: "Explore complete plans and manage your own.",
                norwegian: "Utforsk treningsplaner og administrer dine egne."
            )
        case .routes:
            return ATHLTHLocalization.choose(
                english: "Explore routes and find those you have saved.",
                norwegian: "Utforsk ruter og finn dem du har lagret."
            )
        }
    }
}

extension ATHLTHPersonalLibrarySection {
    /// Keep old deep-link identifiers intact while routing iPad taps to the
    /// canonical combined categories in Studio's detail area.
    var studioLibraryPage: ATHLTHStudioLibraryPage {
        switch self {
        case .exercises: .exercises
        case .routes: .routes
        case .trainingPlans: .trainingPlans
        case .workouts: .workouts
        }
    }
}

/// A responsive iPad library workspace in the main NavigationSplitView
/// detail column. The hub uses wide cards; individual categories use the
/// existing list/grid navigation and adapt to the actual detail-column width.
struct ATHLTHiPadLibraryWorkspaceView: View {
    let page: ATHLTHStudioLibraryPage
    let onSelect: (ATHLTHStudioLibraryPage) -> Void
    let onBack: () -> Void
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var library: ExerciseLibraryStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var inspectedExerciseID: UUID?

    private let ink = ATHLTHStudioStyle.ink
    private let gold = ATHLTHStudioStyle.gold
    private let canvas = ATHLTHStudioStyle.canvas

    var body: some View {
        GeometryReader { geometry in
            let useRail = ATHLTHStudioLibraryLayoutPolicy.usesRail(
                page: page, availableWidth: geometry.size.width,
                accessibility: dynamicTypeSize.isAccessibilitySize
            )
            if useRail {
                HStack(spacing: 0) {
                    libraryRail
                        .frame(width: ATHLTHStudioLibraryLayoutPolicy.railWidth)
                    Divider()
                    categoryContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .id(page)
                }
            } else {
                VStack(spacing: 0) {
                    compactNavigation
                    Divider()
                    Group {
                        if page == .overview {
                            categoryCards
                        } else {
                            categoryContent
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(page)
                }
            }
        }
        .background(canvas.ignoresSafeArea())
        .onChange(of: session.profile.userID) { _, _ in inspectedExerciseID = nil }
        .onChange(of: session.signedIn) { _, signedIn in if !signedIn { inspectedExerciseID = nil } }
        .onChange(of: page) { _, _ in inspectedExerciseID = nil }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("athlth-ipad-library-workspace")
    }

    private var libraryRail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button(action: onBack) {
                    Label("Studio", systemImage: "chevron.left")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ink)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-ipad-library-back")

                Text(ATHLTHLocalization.choose(english: "LIBRARY", norwegian: "BIBLIOTEK"))
                    .font(.caption2.weight(.semibold))
                    .tracking(1.6)
                    .foregroundStyle(gold)
                    .accessibilityAddTraits(.isHeader)

                VStack(spacing: 6) {
                    ForEach(ATHLTHStudioLibraryPage.allCases) { destination in
                        Button {
                            if destination != page { onSelect(destination) }
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: destination.symbol)
                                    .frame(width: 20)
                                    .accessibilityHidden(true)
                                Text(destination == .overview
                                     ? ATHLTHLocalization.choose(english: "Overview", norwegian: "Oversikt")
                                     : destination.title)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .font(.subheadline.weight(destination == page ? .semibold : .medium))
                            .foregroundStyle(ink)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 46, alignment: .leading)
                            .background(
                                destination == page ? gold.opacity(0.19) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(destination == page ? [.isSelected] : [])
                        .accessibilityIdentifier("athlth-ipad-library-nav-\(destination.rawValue)")
                    }
                }
            }
            .padding(14)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(canvas)
        .accessibilityIdentifier("athlth-ipad-library-category-rail")
    }

    /// One compact library switcher instead of a back header followed by a
    /// second full-width category header. Keeps iPad content above the fold.
    private var compactNavigation: some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                Label(
                    ATHLTHLocalization.choose(english: "Studio", norwegian: "Studio"),
                    systemImage: "chevron.left"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ink)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-ipad-library-back")

            Rectangle()
                .fill(ATHLTHStudioStyle.outline.opacity(0.7))
                .frame(width: 1, height: 27)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ATHLTHStudioLibraryPage.allCases) { destination in
                        Button {
                            if destination != page { onSelect(destination) }
                        } label: {
                            Label(destination.title, systemImage: destination.symbol)
                                .font(.caption.weight(
                                    destination == page ? .semibold : .medium
                                ))
                                .lineLimit(1)
                                .foregroundStyle(destination == page ? Color.white : ink)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 39)
                                .background(
                                    destination == page ? ink : Color.white.opacity(0.88),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(destination == page ? [.isSelected] : [])
                        .accessibilityIdentifier(
                            "athlth-ipad-library-nav-\(destination.rawValue)"
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 17)
        // Match the compact secondary-page header: controls retain their
        // minimum 44pt hit area without a second band of vertical padding.
    }

    private var categoryCards: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(ATHLTHLocalization.choose(
                            english: "YOUR TRAINING SPACE",
                            norwegian: "DITT TRENINGSBIBLIOTEK"
                        ))
                        .font(.caption2.weight(.semibold))
                        .tracking(2)
                        .foregroundStyle(gold)

                        Text(page.title)
                            .font(.system(size: 35, weight: .semibold, design: .serif))
                            .foregroundStyle(ink)

                        Text(page.detail)
                            .font(.subheadline)
                            .foregroundStyle(ink.opacity(0.65))
                    }

                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.flexible(), spacing: 18),
                            count: ATHLTHStudioLibraryLayoutPolicy.overviewColumns(
                                availableWidth: geometry.size.width,
                                accessibility: dynamicTypeSize.isAccessibilitySize
                            )
                        ),
                        spacing: 16
                    ) {
                        ForEach(ATHLTHStudioLibraryPage.allCases.filter {
                            $0 != .overview
                        }) { destination in
                            libraryCard(destination, artworkHeight: geometry.size.width >= 850 ? 200 : 148)
                        }
                    }
                }
                .frame(maxWidth: 1100, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 48)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func libraryCard(
        _ destination: ATHLTHStudioLibraryPage,
        artworkHeight: CGFloat
    ) -> some View {
        Button {
            onSelect(destination)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                GeometryReader { geometry in
                    ZStack(alignment: .topTrailing) {
                        if let artwork = destination.artwork {
                            Image(artwork)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .clipped()
                                .accessibilityHidden(true)
                        }
                        LinearGradient(colors: [.black.opacity(0.18), .clear],
                                       startPoint: .topTrailing, endPoint: .bottomLeading)
                        Image(systemName: "arrow.up.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink)
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(0.94), in: Circle())
                            .padding(14)
                            .accessibilityHidden(true)
                    }
                }
                .frame(height: artworkHeight)
                .background(gold.opacity(0.12))

                VStack(alignment: .leading, spacing: 7) {
                    Label(destination.title, systemImage: destination.symbol)
                        .font(.system(.title2, design: .serif).weight(.semibold))
                        .foregroundStyle(ink)
                    Text(destination.detail)
                        .font(.subheadline)
                        .foregroundStyle(ink.opacity(0.67))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                .background(.white.opacity(0.92))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 23))
            .overlay {
                RoundedRectangle(cornerRadius: 23)
                    .strokeBorder(gold.opacity(0.17), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: ink.opacity(0.035), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlth-ipad-library-card-\(destination.rawValue)")
    }

    @ViewBuilder
    private var categoryContent: some View {
        switch page {
        case .overview:
            EmptyView()
        case .exercises:
            exerciseWorkspace
        case .workouts:
            ATHLTHUnifiedWorkoutsLibraryView()
        case .trainingPlans:
            ATHLTHStudioLibraryDetailWorkspace {
                ATHLTHUnifiedPlansLibraryView()
            }
        case .routes:
            ATHLTHStudioLibraryDetailWorkspace {
                RouteLibraryListView(source: .database)
            }
        }
    }

    /// Keep the original library mounted while selecting exercises, so
    /// search, pagination, filters and the scroll position are retained.
    private var exerciseWorkspace: some View {
        GeometryReader { geometry in
            let width = ATHLTHStudioLibraryInspectorPolicy.width(
                availableWidth: geometry.size.width,
                accessibility: dynamicTypeSize.isAccessibilitySize)
            HStack(spacing: 0) {
                ExerciseLibraryView(source: .library, onInspect: width == nil ? nil : { entry in
                    inspectedExerciseID = entry.id
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let width, let id = inspectedExerciseID,
                   session.signedIn, let entry = library.entry(withID: id) {
                    Divider()
                    NavigationStack {
                        ExerciseDetailView(entry: entry, selectionTitle: nil, onSelect: nil,
                                           onDeleted: { inspectedExerciseID = nil })
                            .id(id)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button {
                                        inspectedExerciseID = nil
                                    } label: {
                                        Label(ATHLTHLocalization.choose(english: "Close details", norwegian: "Lukk detaljer"), systemImage: "xmark")
                                    }
                                }
                            }
                    }
                    .frame(width: width)
                    .accessibilityIdentifier("athlth-ipad-library-exercise-inspector")
                }
            }
        }
    }

}


/// A wide inspector must leave enough space for the canonical filter/grid
/// column. Narrow windows use the original pushed exercise details.
enum ATHLTHStudioLibraryInspectorPolicy {
    static func width(availableWidth: CGFloat, accessibility: Bool) -> CGFloat? {
        guard availableWidth.isFinite, availableWidth >= 900, !accessibility else { return nil }
        return min(440, max(340, availableWidth * 0.40))
    }
}

enum ATHLTHStudioLibraryLayoutPolicy {
    static let railWidth: CGFloat = 198

    static func usesRail(page: ATHLTHStudioLibraryPage, availableWidth: CGFloat, accessibility: Bool) -> Bool {
        page != .overview && availableWidth.isFinite && availableWidth >= 760 && !accessibility
    }

    static func overviewColumns(availableWidth: CGFloat, accessibility: Bool) -> Int {
        availableWidth.isFinite && availableWidth >= 640 && !accessibility ? 2 : 1
    }

    static func focusesLibrary(_ page: ATHLTHStudioLibraryPage?) -> Bool {
        guard let page else { return false }
        return page != .overview
    }
}


/// Only the library list receives this action; nested detail navigation
/// remains ordinary navigation. Narrow windows keep the original push flow.
private struct ATHLTHLibraryInspectKey: EnvironmentKey {
    static let defaultValue: (@MainActor @Sendable (String, AnyView) -> Void)? = nil
}

extension EnvironmentValues {
    var athlthLibraryInspect: (@MainActor @Sendable (String, AnyView) -> Void)? {
        get { self[ATHLTHLibraryInspectKey.self] }
        set { self[ATHLTHLibraryInspectKey.self] = newValue }
    }
}

struct ATHLTHStudioLibraryDetailLink<Destination: View, Label: View>: View {
    @Environment(\.athlthLibraryInspect) private var inspect
    let id: String
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label

    var body: some View {
        if let inspect {
            Button { inspect(id, AnyView(destination())) } label: { label() }
        } else {
            NavigationLink(destination: destination, label: label)
        }
    }
}

struct ATHLTHStudioLibraryDetailWorkspace<Content: View>: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedID: String?
    @State private var selectedDetail: AnyView?
    @ViewBuilder let content: () -> Content

    var body: some View {
        if ATHLTHDeviceRole.isIPad {
            ipadWorkspace
        } else {
            content()
        }
    }

    private var ipadWorkspace: some View {
        GeometryReader { geometry in
            workspaceLayout(width: ATHLTHStudioLibraryInspectorPolicy.width(
                availableWidth: geometry.size.width,
                accessibility: dynamicTypeSize.isAccessibilitySize))
        }
        .onChange(of: session.profile.userID) { _, _ in close() }
        .onChange(of: session.signedIn) { _, signedIn in
            if !signedIn { close() }
        }
    }

    private func inspectionAction(enabled: Bool) -> (@MainActor @Sendable (String, AnyView) -> Void)? {
        guard enabled else { return nil }
        return { id, detail in
            selectedID = id
            selectedDetail = detail
        }
    }

    private func workspaceLayout(width: CGFloat?) -> some View {
        HStack(spacing: 0) {
            content()
                .environment(\.athlthLibraryInspect, inspectionAction(enabled: width != nil))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let width, let selectedID, let selectedDetail, session.signedIn {
                Divider()
                detailInspector(id: selectedID, detail: selectedDetail, width: width)
            }
        }
        .onChange(of: width == nil) { _, narrow in
            if narrow { close() }
        }
    }

    private func detailInspector(id: String, detail: AnyView, width: CGFloat) -> some View {
        NavigationStack {
            detail
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(action: close) {
                            Image(systemName: "xmark")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Close details", norwegian: "Lukk detaljer"))
                    }
                }
        }
        .id(id)
        .frame(width: width)
        .accessibilityIdentifier("athlth-ipad-library-detail-inspector")
    }

    private func close() {
        selectedID = nil
        selectedDetail = nil
    }
}
