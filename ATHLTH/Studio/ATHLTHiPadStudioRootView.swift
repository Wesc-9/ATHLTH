import SwiftUI
import OSLog

/// A small, non-generic navigation child. SwiftUI evaluates the factory in
/// its own body update, rather than synchronously inside split/stack init.
/// Keep the factory out of the native navigation initializer's stack frame.
@MainActor
private struct ATHLTHStudioDeferredNavigationContent: View {
    let makeContent: @MainActor () -> AnyView

    @inline(never)
    var body: some View { makeContent() }
}

/// Separate iPad presentation over the same stores used by iPhone.
/// The sidebar is permanent in regular-width landscape windows; the system
/// collapses columns naturally when Stage Manager provides a narrow window.
/// Fixed-width iPad sidebar, with one native NavigationSplitView toggle.
/// System visibility is persisted per scene; no duplicate hamburger view.
enum ATHLTHStudioSidebarLayoutPolicy {
    static let fixedWidth: CGFloat = 280

    /// The native toolbar button alternates between the sidebar and detail.
    static func toggled(_ visibility: NavigationSplitViewVisibility) -> NavigationSplitViewVisibility {
        visibility == .all ? .detailOnly : .all
    }
}

private enum ATHLTHStudioDestination: String, CaseIterable, Identifiable {
    case overview, train, planner, insights, history, explore, community, coach, settings
    var id: String { rawValue }

    var label: String {
        switch self {
        case .overview: return ATHLTHLocalization.choose(english: "Overview", norwegian: "Oversikt")
        case .train: return ATHLTHLocalization.choose(english: "Train now", norwegian: "Tren nå")
        case .planner: return ATHLTHLocalization.choose(english: "Plan Studio", norwegian: "Plan Studio")
        case .insights: return ATHLTHLocalization.choose(english: "Insights Lab", norwegian: "Innsiktslab")
        case .history: return ATHLTHLocalization.choose(english: "Workout history", norwegian: "Treningshistorikk")
        case .explore: return ATHLTHLocalization.choose(english: "Explore", norwegian: "Utforsk")
        case .community: return ATHLTHLocalization.choose(english: "Community", norwegian: "Fellesskap")
        case .coach: return "ATHLTH Coach"
        case .settings: return ATHLTHLocalization.choose(english: "Settings", norwegian: "Innstillinger")
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .train: "play.circle"
        case .planner: "calendar"
        case .insights: "chart.xyaxis.line"
        case .history: "clock.arrow.circlepath"
        case .explore: "map.fill"
        case .community: "person.3"
        case .coach: "sparkles"
        case .settings: "gearshape"
        }
    }
}

/// Intent thresholds for the iPad message-panel grip and header.
/// The conversation area never installs these gestures: it must retain
/// exactly the same horizontal scroll, attachments and interactions as iPhone.
enum ATHLTHStudioInboxPanelGesturePolicy {
    static func shouldOpen(translation: CGSize) -> Bool {
        translation.width <= -30 &&
            abs(translation.height) <= abs(translation.width) * 0.55
    }

    static func shouldClose(translation: CGSize) -> Bool {
        translation.width >= 85 &&
            abs(translation.height) <= abs(translation.width) * 0.55
    }
}

/// Owns the unread badge so incoming messages do not invalidate the
/// entire iPad Studio navigation tree.
private struct ATHLTHStudioInboxSidebarButton: View {
    @EnvironmentObject private var messaging: MessagingStore

    let selected: Bool
    let ink: Color
    let action: () -> Void

    private var unread: Int {
        max(0, messaging.unreadCount + messaging.messageRequestCount)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 17))
                    .frame(width: 24)

                Text(ATHLTHLocalization.choose(
                    english: "Inbox",
                    norwegian: "Innboks"
                ))
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .lineLimit(1)

                Spacer(minLength: 0)

                if unread > 0 {
                    Text(unread > 99 ? "99+" : "\(unread)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ink)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 23)
                        .background(
                            ATHLTHTheme.premiumGoldSoft,
                            in: Capsule()
                        )
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(selected ? ink : ink.opacity(0.78))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.white)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(
            unread > 0
                ? ATHLTHLocalization.choose(
                    english: "\(unread) unread",
                    norwegian: "\(unread) uleste"
                )
                : ATHLTHLocalization.choose(
                    english: "No unread messages",
                    norwegian: "Ingen uleste meldinger"
                )
        )
        .accessibilityIdentifier("athlth-ipad-sidebar-inbox")
        .keyboardShortcut("m", modifiers: [.command, .shift])
    }
}

struct ATHLTHiPadStudioRootView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMessagePanelMotion
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var studioPlanSync: ATHLTHStudioPlanSyncStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var goalStore: GoalStore
    @EnvironmentObject private var goalAccountSync: ATHLTHGoalAccountSyncStore
    @SceneStorage("athlth.studio.selectedDestination")
    private var savedDestination = ATHLTHStudioDestination.overview.rawValue
    @SceneStorage("athlth.studio.selectedLibraryPage")
    private var savedLibraryPage = ""
    @SceneStorage("athlth.studio.selectedSidebarPage")
    private var savedSidebarPage = ""
    @SceneStorage("athlth.studio.selectedCommunityTab")
    private var savedCommunityTab = ATHLTHCommunityMainTab.overview.rawValue
    @SceneStorage("athlth.studio.selectedHomeDayEpoch")
    private var savedHomeDayEpoch: Double = 0
    @State private var selection: ATHLTHStudioDestination = .overview
    /// onAppear can fire after a full-screen presentation or scene return.
    /// Restoring SceneStorage again would rewind in-progress navigation.
    @State private var didRestoreStudioScene = false
    // A repeated Home tap scrolls to the top; it must NOT destroy the
    // dashboard and restart its HealthKit, community and live child tasks.
    @State private var homeScrollRequest = 0
    @State private var communityTab: ATHLTHCommunityMainTab = .overview
    @State private var selectedWorkout: WorkoutSummary?
    @State private var recordedSummaryDestination: WorkoutSummary?
    @State private var pendingRecordedSummary: WorkoutSummary?
    @State private var inspectedWeekDate: Date?
    @State private var showingWorkoutDetail = false
    @State private var pendingWeekTrainLaunch = false
    @State private var pendingWeekStandaloneWorkout: PlannedSession?
    @State private var pendingWeekPlanOverview: ATHLTHStudioSchedule.Occurrence?
    @State private var selectedCalendarPlanOverview: ATHLTHStudioSchedule.Occurrence?
    @State private var pendingCalendarPlanDetail = false
    @State private var pendingCalendarPlanStart: ATHLTHStudioSchedule.Occurrence?
    @State private var pendingCalendarPlanResume: ATHLTHStudioSchedule.Occurrence?
    @State private var selectedHomeWeekDate: Date = .now
    /// Side-menu libraries live in the Studio detail column.
    @State private var libraryPage: ATHLTHStudioLibraryPage?
    /// Reset pushed detail cards when switching sidebar destinations.
    @State private var detailNavigationPath = NavigationPath()
    // Per-window, account-scoped checkpoint for Codable NavigationStack
    // destinations. SwiftUI occasionally discards the detail host when the
    // scene backgrounds; never silently rewind to the Studio root on resume.
    @SceneStorage("athlth.studio.detailPath") private var savedDetailPath: Data?
    @SceneStorage("athlth.studio.detailPathAccount") private var savedDetailPathAccount = ""
    // Some destination-based links do not round-trip through NavigationPath.
    // Recreating the detail stack when a sidebar item is tapped guarantees
    // that a deep Settings/Widgets page cannot remain above the new destination.
    @State private var detailNavigationIdentity = UUID()
    /// The right inspector is for Messages only; Activity remains in Notifications.
    @State private var showingInspector = false
    /// Secondary Studio tools also replace the detail column, not modal sheets.
    @State private var sidebarPage: ATHLTHSideMenuDestination?
    @State private var sidebarSearchQuery = ""
    @SceneStorage("athlth.studio.libraryExpanded") private var libraryExpanded = false
    // A user-controlled, per-window preference independent of the active page.
    @SceneStorage("athlth.studio.sidebarUserVisible") private var sidebarUserVisible = true
    @State private var sidebarVisibility: NavigationSplitViewVisibility = .all
    /// Trial on the picture branch only: which value opens the menu.
    private static let startTrial = ProcessInfo.processInfo.arguments
        .first { $0.hasPrefix("--athlth-ipad-start=") }
        .map { String($0.dropFirst("--athlth-ipad-start=".count)) }
    private static var sidebarOpen: NavigationSplitViewVisibility {
        switch startTrial {
        case "detail", "own": .doubleColumn
        case "detailauto": .automatic
        default: .all
        }
    }
    /// Every change the system itself asks for is written down with its caller.
    private var messagesShown: Binding<Bool> {
        Binding(
            get: { showingInspector },
            set: { shown in
                let caller = Thread.callStackSymbols.dropFirst().prefix(14)
                    .map { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst().joined(separator: " ").prefix(140) }
                    .joined(separator: " <- ")
                Logger(subsystem: "com.wesc9.athlth", category: "StartTrial")
                    .notice("system sets messages \(shown ? "open" : "closed", privacy: .public) from \(caller, privacy: .public)")
                if Self.startTrial == "closure", shown { return }
                showingInspector = shown
            }
        )
    }
    @State private var focusedPlanningDate: Date?
    @AppStorage(ATHLTHShortcutNavigation.preferenceKey) private var shortcutNavigationToken = ""
    @State private var trainRequest: ATHLTHTrainNavigationRequest?
    @State private var showingTrain = false
    @State private var studioStartChoice: ATHLTHStudioSchedule.Occurrence?
    @State private var pendingStandaloneStart: ATHLTHStudioSchedule.Occurrence?
    @State private var pendingStandaloneResume: PlannedSession?
    @StateObject private var registeredPhone = ATHLTHRegisteredPhoneAvailability()
    @State private var pendingStudioStart: StudioStartAction?

    private enum StudioStartAction {
        case local(ATHLTHStudioSchedule.Occurrence)
        case relay(ATHLTHStudioSchedule.Occurrence, WorkoutCaptureDevice)
    }
    @State private var studioLocalLaunch: StudioLocalLaunch?
    @State private var studioLaunchInProgress = false
    @State private var studioLaunchError: String?
    @State private var studioLastRelayAt = Date.distantPast

    private struct StudioLocalLaunch: Identifiable {
        let workout: PlannedSession
        let planID: UUID?
        var id: UUID { workout.id }
    }

    @State private var selectedStandaloneWorkout: PlannedSession?
    @State private var showingPlanSync = false
    @State private var showingPresentation = false

    private let resetNavigationOnLaunch: Bool
    private let canvas = ATHLTHSidebarPalette.canvas
    private var ink: Color { ATHLTHTheme.primaryText }
    private var gold: Color { ATHLTHTheme.premiumGold }

    private var messagePanelAnimation: Animation? {
        reduceMessagePanelMotion ? nil : .easeInOut(duration: 0.20)
    }

    init(resetNavigationOnLaunch: Bool = false) {
        self.resetNavigationOnLaunch = resetNavigationOnLaunch
        // Reuse the smoke-test tab argument to inspect actual Studio pages.
        let argument = ProcessInfo.processInfo.arguments.first {
            $0.hasPrefix("--athlth-compatibility-tab=")
        }
        let index = argument.flatMap {
            Int($0.dropFirst("--athlth-compatibility-tab=".count))
        } ?? 0
        let destinations: [ATHLTHStudioDestination] = [
            .overview, .planner, .insights, .explore, .community
        ]
        let defaultDestination = destinations[min(max(0, index), 4)]
        #if targetEnvironment(simulator)
        let destinationPrefix = "--athlth-compatibility-studio-destination="
        let requestedDestination = ProcessInfo.processInfo.arguments
            .first(where: { $0.hasPrefix(destinationPrefix) })
            .flatMap { ATHLTHStudioDestination(rawValue: String($0.dropFirst(destinationPrefix.count))) }
        let initial = requestedDestination ?? defaultDestination
        #else
        let initial = defaultDestination
        #endif
        let libraryArgument = ProcessInfo.processInfo.arguments.first {
            $0.hasPrefix("--athlth-compatibility-library=")
        }
        let libraryPreview = libraryArgument.flatMap {
            ATHLTHStudioLibraryPage(
                rawValue: String(
                    $0.dropFirst("--athlth-compatibility-library=".count)
                )
            )
        }
        // Exercise the real Profile destination in iPad crash regression smoke.
        let sidebarArgument = ProcessInfo.processInfo.arguments.first {
            $0.hasPrefix("--athlth-compatibility-sidebar=")
        }
        let sidebarPreview = sidebarArgument.flatMap {
            ATHLTHSideMenuDestination(rawValue: String(
                $0.dropFirst("--athlth-compatibility-sidebar=".count)
            ))
        }
        let plannerPreview = ProcessInfo.processInfo.arguments.contains(
            "--athlth-compatibility-workout-planner"
        )
        _selection = State(initialValue: resetNavigationOnLaunch || plannerPreview ? .overview : initial)
        _libraryPage = State(initialValue: resetNavigationOnLaunch || plannerPreview ? nil : libraryPreview)
        _sidebarPage = State(initialValue: resetNavigationOnLaunch || plannerPreview ? nil : sidebarPreview)
        _focusedPlanningDate = State(initialValue: !resetNavigationOnLaunch && plannerPreview
            ? Calendar.current.startOfDay(for: .now) : nil)
        // Plan Studio and every other destination start with the same menu.
        _sidebarVisibility = State(initialValue: Self.sidebarOpen)
    }

    @AppStorage("athlth.appearance.theme") private var appearanceTheme = ATHLTHAppearance.champagne.rawValue

    var body: some View {
        let _ = appearanceTheme
        studioWeekPresentation(studioInspectorPresentation(studioNavigationContent))
    }

    // Build 160 on physical iPad overflowed its main-thread stack while
    // resolving the generic sheet/cover/task type in studioPresentationContent.
    // Concrete AnyView input/output and non-inlined factories bound the
    // metadata depth; an opaque some View getter alone does not.
    // Preserve modifier order, bindings and dismissal handlers.
    @inline(never)
    private func studioInspectorPresentation(_ content: AnyView) -> AnyView {
        let shown: AnyView = switch Self.startTrial {
        case "detail", "detailauto", "own": content
        case nil, "today": AnyView(content.inspector(isPresented: $showingInspector) { messagesPanel() })
        default: AnyView(content.inspector(isPresented: messagesShown) { messagesPanel() })
        }
        return AnyView(shown
        .athlthStablePresentationBoundary()
        #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
        .background { GarminPersonalAccountBoundary().frame(width: 0, height: 0) }
        #endif
        )
    }

    @ViewBuilder
    private func messagesPanel() -> some View {
        // The message view now owns its back, search and compose controls.
        // Removing the separate "Inbox panel" bar gives the messages
        // their full height and prevents duplicate navigation chrome.
        NavigationStack {
            MessageInboxDestinationView(
                onBack: {
                    withAnimation(messagePanelAnimation) {
                        showingInspector = false
                    }
                },
                isInspectorPanel: true
            )
        }
        // Ensure a previous account's open thread cannot be reused.
        .id(session.profile.userID)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(canvas)
        .inspectorColumnWidth(min: 340, ideal: 420, max: 510)
    }

    @inline(never)
    private func studioWeekPresentation(_ content: AnyView) -> AnyView {
        AnyView(content
        .sheet(isPresented: $showingWorkoutDetail, onDismiss: {
            inspectedWeekDate = nil
            selectedWorkout = nil
            if let workout = pendingRecordedSummary {
                pendingRecordedSummary = nil
                recordedSummaryDestination = workout
                return
            }
            // Launch a selected workout only after the detail sheet has
            // fully dismissed, avoiding competing modal presentations.
            if pendingWeekTrainLaunch {
                pendingWeekTrainLaunch = false
                showingTrain = true
            } else if let occurrence = pendingWeekPlanOverview {
                pendingWeekPlanOverview = nil
                selectedCalendarPlanOverview = occurrence
            } else if let standalone = pendingWeekStandaloneWorkout {
                pendingWeekStandaloneWorkout = nil
                selectedStandaloneWorkout = standalone
            }
        }) {
            // Week days and recorded workouts remain accessible without
            // occupying the Inbox-only right panel.
            NavigationStack {
                VStack(spacing: 0) {
                    HStack {
                        if selectedWorkout != nil && inspectedWeekDate != nil {
                            Button {
                                selectedWorkout = nil
                            } label: {
                                Label(
                                    ATHLTHLocalization.choose(
                                        english: "Back to selected day",
                                        norwegian: "Tilbake til valgt dag"
                                    ),
                                    systemImage: "chevron.left"
                                )
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(ink)
                        }
                        Spacer(minLength: 0)
                        Button {
                            showingWorkoutDetail = false
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Close", norwegian: "Lukk"
                                ),
                                systemImage: "xmark"
                            )
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ink)
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)

                    Divider().opacity(0.35)

                    if let selectedWorkout {
                        ATHLTHStudioWorkoutInspectionView(workout: selectedWorkout)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let inspectedWeekDate {
                        ATHLTHStudioWeekDayInspectorView(
                            date: inspectedWeekDate,
                            onOpenWorkout: { openWeekWorkout($0, start: false) },
                            onStartWorkout: { openWeekWorkout($0, start: true) },
                            onSendToWatch: sendWeekWorkoutToWatch,
                            onInspectRecorded: inspectRecordedFromWeek,
                            onPlanWorkout: planFromWeekDay
                        )
                        .id(Calendar.current.startOfDay(for: inspectedWeekDate))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .background(canvas.ignoresSafeArea())
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        )
    }

    private var studioPresentationContent: AnyView {
        let shell = AnyView(
        studioSplitView
        .navigationSplitViewStyle(.balanced)
        .athlthStablePresentationBoundary()
        // A single root-level, read-only full-screen spectator handles both
        // running and strength. Do not display a second legacy floating card.
        // iPhone/iPad share the workout engine; only Studio navigation and
        // adaptive side-by-side presentation differ on iPad.
        .environment(\.athlthStudioFullscreenEditing, true)
        .tint(gold)
        )
        let training = studioTrainPresentations(shell)
        let calendar = studioCalendarPresentations(training)
        let panels = studioPanelPresentations(calendar)
        let standalone = studioStandalonePresentation(panels)
        return studioGoalSyncTask(standalone)
    }

    @inline(never)
    private func studioTrainPresentations(_ content: AnyView) -> AnyView {
        AnyView(content
        .fullScreenCover(isPresented: $showingTrain.keepingPresentedWhenInactive(scenePhase)) {
            ATHLTHStudioTrainWorkspaceView(navigationRequest: $trainRequest)
        }
        .athlthStablePresentationBoundary()
        .fullScreenCover(item: $studioLocalLaunch) { launch in
            StructuredWorkoutSessionView(
                workout: launch.workout, linkedPlanID: launch.planID
            )
            .environmentObject(session)
        }
        )
    }

    @inline(never)
    private func studioCalendarPresentations(_ content: AnyView) -> AnyView {
        AnyView(content
        .sheet(item: $selectedCalendarPlanOverview, onDismiss: {
            if pendingCalendarPlanDetail {
                pendingCalendarPlanDetail = false
                showingTrain = true
            } else if let item = pendingCalendarPlanResume {
                pendingCalendarPlanResume = nil
                if ATHLTHStructuredCaptureAdmission.activeWorkoutID == item.workout.id {
                    studioLocalLaunch = StudioLocalLaunch(workout: ATHLTHUnifiedWorkout.timedNonCardioProjection(from: item.workout) ?? item.workout, planID: item.planID)
                }
            } else if let item = pendingCalendarPlanStart {
                pendingCalendarPlanStart = nil
                openStudioWorkoutStart(item)
            }
        }) { item in
            studioCalendarPlanOverview(item)
                .presentationSizing(.page)
                .presentationDetents([.large])
        }
        .sheet(item: $studioStartChoice, onDismiss: performPendingStudioStart) { item in
            studioDevicePicker(item)
        }
        .alert(
            ATHLTHLocalization.choose(english: "Unable to start workout", norwegian: "Kunne ikke starte økten"),
            isPresented: Binding(
                get: { studioLaunchError != nil },
                set: { if !$0 { studioLaunchError = nil } }
            )
        ) {
            Button("OK") { studioLaunchError = nil }
        } message: {
            Text(studioLaunchError ?? "")
        }
        .athlthStablePresentationBoundary()
        )
    }

    @inline(never)
    private func studioPanelPresentations(_ content: AnyView) -> AnyView {
        AnyView(content
        .sheet(isPresented: $showingPlanSync) {
            ATHLTHStudioPlanSyncPanel(sync: studioPlanSync)
                .environmentObject(session)
        }
        .fullScreenCover(isPresented: $showingPresentation) {
            ATHLTHStudioPresentationView()
        }
        )
    }

    @inline(never)
    private func studioStandalonePresentation(_ content: AnyView) -> AnyView {
        AnyView(content
        .sheet(item: $selectedStandaloneWorkout, onDismiss: {
            if let resume = pendingStandaloneResume {
                pendingStandaloneResume = nil
                guard ATHLTHStructuredCaptureAdmission.activeWorkoutID == resume.id else { return }
                studioLocalLaunch = StudioLocalLaunch(workout: ATHLTHUnifiedWorkout.timedNonCardioProjection(from: resume) ?? resume, planID: nil)
            } else if let start = pendingStandaloneStart {
                pendingStandaloneStart = nil
                openStudioWorkoutStart(start)
            }
        }) { workout in
            Group {
                if ATHLTHStudioSharedWorkoutStatus.isShared(workout) {
                    NavigationStack {
                        PlannedWorkoutLobbyView(workout: workout, onStartWorkout: { _, device in
                            relayApprovedStudioSharedWorkout(workoutID: workout.id, device: device)
                        }, calendarOverview: true)
                    }
                } else {
                    ATHLTHStudioStandaloneWorkoutDetailView(workoutID: workout.id, onStartSharedWorkout: { _, device in
                        relayApprovedStudioSharedWorkout(workoutID: workout.id, device: device)
                    }, onStartIndividualWorkout: { selected in
                        pendingStandaloneStart = .init(id: "calendar-\(selected.id)", workout: selected, date: selected.scheduledStart ?? .now, planTitle: nil, planID: nil)
                        selectedStandaloneWorkout = nil
                    }, onResumeIndividualWorkout: { selected in
                        pendingStandaloneResume = selected
                        selectedStandaloneWorkout = nil
                    })
                }
            }
                .presentationSizing(.page)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        )
    }

    @inline(never)
    private func studioGoalSyncTask(_ content: AnyView) -> AnyView {
        AnyView(content
        // Keep goal sync live while Studio is foregrounded, as on iPhone.
        .task(id: "\(session.profile.userID.uuidString)|\(session.signedIn)|\(String(describing: scenePhase))") {
            guard session.signedIn, scenePhase == .active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(20)) }
                catch { return }
                guard !Task.isCancelled, session.signedIn, scenePhase == .active else { return }
                await goalAccountSync.sync(session: session, goals: goalStore)
            }
        }
        )
    }

    private var studioLifecycleContent: AnyView {
        let launch = studioLaunchLifecycle(studioPresentationContent)
        let account = studioAccountLifecycle(launch)
        return studioSceneLifecycle(account)
    }

    @inline(never)
    private func studioLaunchLifecycle(_ content: AnyView) -> AnyView {
        AnyView(content
        .task(id: "\(shortcutNavigationToken)|\(scenePhase == .active)|\(session.signedIn)") {
            guard scenePhase == .active, session.signedIn,
                  let route = ATHLTHShortcutNavigation.consume(shortcutNavigationToken) else { return }
            switch route {
            case .coach:
                openStudio(.coach)
            case .today:
                openStudio(.train)
                trainRequest = .today
                showingTrain = true
            case .plan:
                openStudio(.planner)
            case .runSetup:
                openStudio(.train)
                trainRequest = .quick(.running)
                showingTrain = true
            case .walkSetup:
                openStudio(.train)
                trainRequest = .quick(.walking)
                showingTrain = true
            case .strengthSetup:
                openStudio(.train)
                trainRequest = .quick(.strength)
                showingTrain = true
            case .sportSetup:
                openStudio(.train)
                trainRequest = .allWorkoutCategories
                showingTrain = true
            }
        }
        .onAppear {
            if !didRestoreStudioScene {
                didRestoreStudioScene = true
                // Restore exactly once per scene/view identity, not again
                // when closing an inspector or returning from background.
                sidebarVisibility = studioAutoFocus
                    ? .detailOnly : (sidebarUserVisible ? Self.sidebarOpen : .detailOnly)
                let compatibilityLaunch = ProcessInfo.processInfo.arguments
                    .contains {
                         $0.hasPrefix("--athlth-compatibility-tab=") ||
                            $0.hasPrefix("--athlth-compatibility-studio-destination=") ||
                            $0.hasPrefix("--athlth-compatibility-library=") ||
                            $0.hasPrefix("--athlth-compatibility-sidebar=") ||
                            $0 == "--athlth-compatibility-workout-planner" ||
                            $0 == "--athlth-compatibility-train-today"
                    }
                if resetNavigationOnLaunch {
                    // Recovery resets navigation only, never workout/account data.
                    // Do not replay a stale detail path that may have caused a crash.
                    clearAccountBoundStudioSelection()
                    communityTab = .overview
                    sidebarVisibility = Self.sidebarOpen
                    Logger(subsystem: "com.wesc9.athlth", category: "Startup")
                        .notice("Studio navigation reset after interrupted launches")
                } else if !compatibilityLaunch {
                    if let restored = ATHLTHStudioDestination(
                        rawValue: savedDestination
                    ) {
                        selection = restored
                    }
                    libraryPage = ATHLTHStudioLibraryPage(
                        rawValue: savedLibraryPage
                    )
                    sidebarPage = ATHLTHSideMenuDestination(
                        rawValue: savedSidebarPage
                    )
                    communityTab = ATHLTHCommunityMainTab(
                        rawValue: savedCommunityTab
                    ) ?? .overview
                    restoreDetailPathIfNeeded()
                    let restoredDate = Date(
                        timeIntervalSince1970: savedHomeDayEpoch
                    )
                    if savedHomeDayEpoch > 0,
                       abs(restoredDate.timeIntervalSinceNow) < 366 * 86_400 {
                        selectedHomeWeekDate = restoredDate
                    }
                }
            }
            #if targetEnvironment(simulator)
            if ATHLTHStoreDemo.isActive, Self.startTrial == nil {
                // Store pictures in portrait: the whole home screen, no panels.
                sidebarVisibility = .detailOnly
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(4))
                    sidebarVisibility = .detailOnly
                    showingInspector = false
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--athlth-compatibility-preview"),
               ProcessInfo.processInfo.arguments.contains("--athlth-compatibility-train-today"),
               selection != .train {
                openTrainToday()
            }
            #endif
            studioPlanSync.switchAccount(
                session.signedIn ? session.profile.userID : nil
            )
            goalAccountSync.switchAccount(
                session.signedIn ? session.profile.userID : nil
            )
            goalAccountSync.scheduleSync(session: session, goals: goalStore)
            if studioPlanSync.enabled {
                Task { await studioPlanSync.sync(session: session) }
            }
        }
        )
    }

    @inline(never)
    private func studioAccountLifecycle(_ content: AnyView) -> AnyView {
        AnyView(content
        .onChange(of: session.profile.userID) { _, _ in
            clearAccountBoundStudioSelection()
            studioPlanSync.switchAccount(
                session.signedIn ? session.profile.userID : nil
            )
            goalAccountSync.switchAccount(
                session.signedIn ? session.profile.userID : nil
            )
            goalAccountSync.scheduleSync(session: session, goals: goalStore)
            if session.signedIn {
                studioPlanSync.scheduleSync(session: session)
            }
        }
        .onChange(of: session.signedIn) { _, signedIn in
            if !signedIn { clearAccountBoundStudioSelection() }
            studioPlanSync.switchAccount(signedIn ? session.profile.userID : nil)
            goalAccountSync.switchAccount(signedIn ? session.profile.userID : nil)
            if signedIn {
                goalAccountSync.scheduleSync(session: session, goals: goalStore)
                studioPlanSync.scheduleSync(session: session)
            }
        }
        .onChange(of: goalStore.goals) { _, _ in
            goalAccountSync.scheduleSync(session: session, goals: goalStore)
        }
        .onReceive(NotificationCenter.default.publisher(
            for: Notification.Name("athlth.goalDocumentDidChange")
        )) { notification in
            guard let accountID = notification.userInfo?["accountID"] as? UUID,
                  session.signedIn, accountID == session.profile.userID else { return }
            goalAccountSync.scheduleSync(session: session, goals: goalStore)
        }
        .onReceive(NotificationCenter.default.publisher(
            for: Notification.Name("athlth.privateMeasurementsDidChange")
        )) { notification in
            guard let accountID = notification.userInfo?["accountID"] as? UUID,
                  session.signedIn, accountID == session.profile.userID else { return }
            goalAccountSync.scheduleSync(session: session, goals: goalStore)
        }
        )
    }

    @inline(never)
    private func studioSceneLifecycle(_ content: AnyView) -> AnyView {
        AnyView(content
        .onChange(of: session.trainingPlans) { _, _ in
            // Saving the local plan remains immediate and independent of
            // network; account sync preserves legacy opt-outs and conflict checks.
            studioPlanSync.scheduleSync(session: session)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // Restore only if UIKit unexpectedly reset the stack while
                // inactive. User-initiated Back/Sidebar actions checkpoint an
                // empty path while active and must never be undone.
                restoreDetailPathIfNeeded()
                goalAccountSync.scheduleSync(session: session, goals: goalStore)
                if studioPlanSync.enabled {
                    Task { await studioPlanSync.sync(session: session) }
                }
            }
        }
        .onChange(of: detailNavigationPath) { _, _ in
            // Background path write-backs are not user navigation and must
            // not erase the last valid foreground checkpoint.
            checkpointDetailPathIfPossible()
        }
        .onChange(of: showingInspector) { _, shown in
            Logger(subsystem: "com.wesc9.athlth", category: "StartTrial")
                .notice("messages \(shown ? "open" : "closed", privacy: .public)")
        }
        .onChange(of: sidebarVisibility) { _, visibility in
            Logger(subsystem: "com.wesc9.athlth", category: "StartTrial")
                .notice("menu \(String(describing: visibility), privacy: .public)")
            persistSidebarVisibility(visibility)
        }
        )
    }

    private var studioNavigationContent: AnyView {
        studioNavigationCheckpoint(studioSelectionObservers(studioLifecycleContent))
    }

    @inline(never)
    private func studioSelectionObservers(_ content: AnyView) -> AnyView {
        AnyView(content
        .onChange(of: selection) { _, destination in
            Logger(subsystem: "com.wesc9.athlth", category: "Navigation").notice("Studio destination: \(destination.rawValue, privacy: .public)")
            // openStudio(_:) already resets navigation and side destinations.
            // Resetting NavigationStack a second time in this observer can
            // race SwiftUI's detail-column transition and leave Home blank.
            // This observer only persists state, including the scene restore
            // path that sets selection directly.
            savedDestination = destination.rawValue
            if destination != .overview { focusedPlanningDate = nil }
        }
        .onChange(of: libraryPage) { _, page in
            Logger(subsystem: "com.wesc9.athlth", category: "Navigation").notice("Studio library: \(page?.rawValue ?? "none", privacy: .public)")
            savedLibraryPage = page?.rawValue ?? ""
            if page != nil { savedSidebarPage = "" }
        }
        .onChange(of: studioAutoFocus) { _, focused in
            sidebarVisibility = focused ? .detailOnly : (sidebarUserVisible ? Self.sidebarOpen : .detailOnly)
        }
        )
    }

    @inline(never)
    private func studioNavigationCheckpoint(_ content: AnyView) -> AnyView {
        AnyView(content
        .onChange(of: sidebarPage) { _, page in
            Logger(subsystem: "com.wesc9.athlth", category: "Navigation").notice("Studio sidebar: \(page?.rawValue ?? "none", privacy: .public)")
            savedSidebarPage = page?.rawValue ?? ""
            if page != nil { savedLibraryPage = "" }
        }
        .onChange(of: communityTab) { _, tab in
            savedCommunityTab = tab.rawValue
        }
        .onChange(of: selectedHomeWeekDate) { _, date in
            savedHomeDayEpoch = date.timeIntervalSince1970
            // Keep the selected day accurate if the week changes while
            // its dedicated detail sheet is displayed.
            if inspectedWeekDate != nil && showingWorkoutDetail &&
                selectedWorkout == nil {
                inspectedWeekDate = Calendar.current.startOfDay(for: date)
            }
        }
        .onChange(of: focusedPlanningDate) { _, newDate in
            if newDate != nil {
                clearWeekInspectorIfNeeded()
                showingInspector = false
            }
            // The focused planning workspace temporarily hides Studio navigation.
        }
        )
    }

    private var studioAutoFocus: Bool {
        ATHLTHStudioLibraryLayoutPolicy.focusesLibrary(libraryPage) ||
            (selection == .overview && libraryPage == nil && sidebarPage == nil && focusedPlanningDate != nil)
    }

    private func persistSidebarVisibility(_ visibility: NavigationSplitViewVisibility) {
        // Persist only user-driven native sidebar changes after restore.
        guard didRestoreStudioScene else { return }
        // Library focus is temporary; never overwrite the saved Studio sidebar preference.
        guard !studioAutoFocus else { return }
        guard visibility != NavigationSplitViewVisibility.automatic else { return }
        sidebarUserVisible = visibility != NavigationSplitViewVisibility.detailOnly
    }

    private var studioSplitView: some View {
        makeStudioSplitView()
    }

    @inline(never)
    private func makeStudioSplitView() -> AnyView {
        AnyView(NavigationSplitView(columnVisibility: $sidebarVisibility) {
            ATHLTHStudioDeferredNavigationContent(makeContent: { makeStudioSidebar() })
                // One system-owned sidebar toggle; no duplicate custom icon.
                .navigationSplitViewColumnWidth(
                    min: ATHLTHStudioSidebarLayoutPolicy.fixedWidth,
                    ideal: ATHLTHStudioSidebarLayoutPolicy.fixedWidth,
                    max: ATHLTHStudioSidebarLayoutPolicy.fixedWidth
                )
        } detail: {
            ATHLTHStudioDeferredNavigationContent(makeContent: { makeStudioDetailWithMessages() })
        })
    }

    @inline(never)
    private func makeStudioSidebar() -> AnyView {
        AnyView(sidebar)
    }

    @inline(never)
    private func makeStudioDetailWithMessages() -> AnyView {
        switch Self.startTrial {
        case "detail", "detailauto":
            AnyView(makeStudioDetailStack().inspector(isPresented: messagesShown) { messagesPanel() })
        case "own":
            AnyView(HStack(spacing: 0) {
                makeStudioDetailStack().frame(maxWidth: .infinity, maxHeight: .infinity)
                if showingInspector {
                    messagesPanel()
                        .frame(width: 380)
                        .transition(.move(edge: .trailing))
                }
            })
        default:
            makeStudioDetailStack()
        }
    }

    @inline(never)
    private func makeStudioDetailStack() -> AnyView {
        AnyView(NavigationStack(path: $detailNavigationPath) {
                ATHLTHStudioDeferredNavigationContent(makeContent: { makeStudioDetailRoot() })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(canvas.ignoresSafeArea())
                    // Overview owns its compact title/metrics inside the
                    // content. Avoid the duplicate large "Overview" title
                    // that previously consumed substantial iPad space.
                    .navigationTitle(
                        libraryPage?.title ??
                            (sidebarPage != nil ? "" :
                                (selection == .overview || selection == .train ? "" : selection.label))
                    )
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationDestination(isPresented: Binding(
                        get: { recordedSummaryDestination != nil },
                        set: { if !$0 { recordedSummaryDestination = nil } }
                    )) {
                        if let workout = recordedSummaryDestination {
                            WorkoutHistoryDetailView(workout: resolvedRecordedSummary(workout))
                        }
                    }
                    // Keep the Overview scroll edge clean: a visible bar
                    // previously rendered as an empty translucent title tile.
                    .toolbarBackground(canvas, for: .navigationBar)
                    .toolbarBackground(
                        (selection == .overview && libraryPage == nil
                            && sidebarPage == nil) || sidebarPage == .profile
                            ? .hidden : .visible,
                        for: .navigationBar
                    )

            }
            // Mount above the entire navigation stack, not inside the
            // destination view. Nested workout NavigationStacks own their
            // own titles/toolbars, but this single handle remains reachable
            // over the top chrome instead of overlapping date/week arrows.
            .overlay(alignment: .topTrailing) {
                if !showingInspector {
                    inboxNavigationHandle
                        .padding(.top, 6)
                        .padding(.trailing, 4)
                }
            }
            .id(detailNavigationIdentity))
    }

    /// One global Inbox affordance in the top navigation bar. It stays
    /// outside day / week controls in every Studio destination, including
    /// the nested Basic and Advanced workout editor.
    private var inboxNavigationHandle: some View {
        Button {
            openMessageHub()
        } label: {
            Image(systemName: "chevron.left")
                .font(.caption.weight(.bold))
                .foregroundStyle(gold)
                .frame(width: 26, height: 40)
                .background(canvas, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(gold.opacity(0.3))
                        .allowsHitTesting(false)
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: "Open Inbox",
            norwegian: "Åpne innboks"
        ))
        .accessibilityIdentifier("athlth-ipad-message-edge")
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Tap or swipe left on this handle to open Inbox",
            norwegian: "Trykk eller sveip mot venstre på håndtaket for å åpne Innboks"
        ))
        .simultaneousGesture(
            DragGesture(minimumDistance: 15)
                .onEnded { value in
                    if ATHLTHStudioInboxPanelGesturePolicy.shouldOpen(
                        translation: value.translation
                    ) {
                        openMessageHub()
                    }
                }
        )
    }

    private func openMessageHub() {
        withAnimation(messagePanelAnimation) {
            showingInspector = true
        }
    }

    @inline(never)
    private func makeStudioDetailRoot() -> AnyView {
        if let libraryPage {
            return AnyView(ATHLTHiPadLibraryWorkspaceView(
                page: libraryPage,
                onSelect: openLibrary,
                onBack: { returnFromSidebarPage() }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        } else if let sidebarPage {
            return AnyView(ATHLTHiPadSidebarPageView(
                destination: sidebarPage,
                onBack: { returnFromSidebarPage() },
                initialSearchQuery: sidebarSearchQuery
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        } else {
            // Do not materialize a nested generic sum of every Studio page.
            return AnyView(ATHLTHStudioDeferredNavigationContent(makeContent: { makeStudioPage() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear {
                    #if targetEnvironment(simulator)
                    if ProcessInfo.processInfo.arguments.contains("--athlth-compatibility-preview") {
                        Logger(subsystem: "com.wesc9.athlth", category: "StudioSmoke")
                            .notice("Studio destination appeared: \(selection.rawValue, privacy: .public)")
                    }
                    #endif
                })
        }
    }

    /// The iPad sidebar follows the same information architecture as the
    /// iPhone Home menu, but opens the real iPad destinations and inspectors.
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("ATHLTH")
                    .font(.system(size: 24, weight: .semibold))
                    .tracking(3)
                    .foregroundStyle(ink)
                Text("STUDIO")
                    .font(.caption.weight(.medium))
                    .tracking(2)
                    .foregroundStyle(gold)
            }
            .padding(.horizontal, 22)
            .padding(.top, 26)
            .padding(.bottom, 17)

            // Keep the top area dedicated to ATHLTH navigation.
            // The signed-in athlete profile is pinned below Settings,
            // matching the iPhone side menu.
            Divider().padding(.horizontal, 18)

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    sidebarPrimaryRows()
                    Divider().padding(.vertical, 7).padding(.horizontal, 10)
                    sidebarTrainingRows()
                    Divider().padding(.vertical, 7).padding(.horizontal, 10)
                    sidebarProgressRows()
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)

            Divider().padding(.horizontal, 18)

            sidebarAction(
                ATHLTHLocalization.choose(english: "Settings", norwegian: "Innstillinger"),
                symbol: "gearshape",
                selected: selection == .settings && libraryPage == nil &&
                    sidebarPage == nil
            ) { openStudio(.settings) }
                .contextMenu {
                    Button {
                        showingPlanSync = true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Account sync", norwegian: "Kontosynkronisering"
                            ), systemImage: "icloud"
                        )
                    }
                    Button {
                        showingPresentation = true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Presentation mode", norwegian: "Presentasjonsmodus"
                            ), systemImage: "rectangle.on.rectangle"
                        )
                    }
                }
                .padding(.horizontal, 11)
                .padding(.top, 10)
                .padding(.bottom, 8)

            // Profile stays pinned to the bottom without a surrounding
            // card border or a divider that visually boxes it in.
            sidebarProfileRow
                .padding(.horizontal, 11)
                .padding(.top, 6)
                .padding(.bottom, 12)
        }
        .background(canvas)
    }

    // Keep each fixed sidebar section behind a small, non-inlined view boundary.
    // A single large tuple of rows can exhaust the physical iPad main-thread
    // stack while ScrollView builds its content in an optimized archive.
    @inline(never)
    private func sidebarPrimaryRows() -> AnyView {
        AnyView(VStack(alignment: .leading, spacing: 4) {
            sidebarAction(
                ATHLTHLocalization.choose(english: "Home", norwegian: "Hjem"),
                symbol: "house",
                selected: selection == .overview && libraryPage == nil &&
                    sidebarPage == nil
            ) { openStudio(.overview) }
            .accessibilityIdentifier("athlth-ipad-sidebar-home")
            .keyboardShortcut("1", modifiers: [.command])

            sidebarAction(
                ATHLTHLocalization.choose(english: "Train now", norwegian: "Tren nå"),
                symbol: "play.circle",
                selected: selection == .train && libraryPage == nil && sidebarPage == nil
            ) {
                openTrainToday()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .accessibilityIdentifier("athlth-ipad-sidebar-quick-train")

            ATHLTHStudioInboxSidebarButton(
                selected: showingInspector,
                ink: ink,
                action: openMessageHub
            )

            sidebarAction(
                ATHLTHLocalization.choose(english: "Notifications", norwegian: "Varsler"),
                symbol: "bell",
                selected: sidebarPage == .notifications
            ) { openSidebarPage(.notifications) }

            ATHLTHGlobalSearchView(embeddedInSideMenu: true, onExpand: { query in
                sidebarSearchQuery = query
                openSidebarPage(.search)
            })
            .id("studio-quick-search")
        }.frame(maxWidth: .infinity, alignment: .leading))
    }

    @inline(never)
    private func sidebarTrainingRows() -> AnyView {
        AnyView(VStack(alignment: .leading, spacing: 4) {
            sidebarAction(
                ATHLTHLocalization.choose(english: "Plan Studio", norwegian: "Plan Studio"),
                symbol: "calendar",
                selected: selection == .planner && libraryPage == nil &&
                    sidebarPage == nil
            ) { openStudio(.planner) }
            .keyboardShortcut("2", modifiers: [.command])

            trainingLibraryShortcut

            sidebarAction(
                ATHLTHLocalization.choose(english: "Explore", norwegian: "Utforsk"),
                symbol: "map.fill",
                selected: selection == .explore && libraryPage == nil &&
                    sidebarPage == nil
            ) { openStudio(.explore) }
            .accessibilityIdentifier("athlth-ipad-sidebar-explore")
            .keyboardShortcut("5", modifiers: [.command])

            sidebarAction(
                ATHLTHLocalization.choose(english: "Train Together", norwegian: "Tren sammen"),
                symbol: "person.2",
                selected: sidebarPage == .trainTogether
            ) { openSidebarPage(.trainTogether) }
            .keyboardShortcut("6", modifiers: [.command])

            sidebarAction(
                ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse"), symbol: "trophy",
                selected: sidebarPage == .arena
            ) {
                openSidebarPage(.arena)
            }
            .keyboardShortcut("7", modifiers: [.command])

            sidebarAction(
                "Ghost Race",
                symbol: "flag.checkered",
                selected: sidebarPage == .ghostRace
            ) { openSidebarPage(.ghostRace) }
            .accessibilityIdentifier("athlth-ipad-sidebar-ghost-race")

            sidebarAction(
                ATHLTHLocalization.choose(english: "Clubs", norwegian: "Klubber"),
                symbol: "person.3",
                selected: sidebarPage == .clubs
            ) { openSidebarPage(.clubs) }
            .contextMenu {
                Button {
                    openStudio(.community)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Community", norwegian: "Fellesskap"
                    ), systemImage: "person.3")
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading))
    }

    @inline(never)
    private func sidebarProgressRows() -> AnyView {
        AnyView(VStack(alignment: .leading, spacing: 4) {
            sidebarAction(
                ATHLTHLocalization.choose(english: "Progress", norwegian: "Fremgang"),
                symbol: "chart.xyaxis.line",
                selected: selection == .insights && libraryPage == nil &&
                    sidebarPage == nil
            ) { openStudio(.insights) }
            .keyboardShortcut("3", modifiers: [.command])

            sidebarAction(
                ATHLTHLocalization.choose(english: "Workout history", norwegian: "Treningshistorikk"),
                symbol: "clock.arrow.circlepath",
                selected: selection == .history && libraryPage == nil && sidebarPage == nil
            ) { openStudio(.history) }
            .keyboardShortcut("9", modifiers: [.command])
            .accessibilityIdentifier("athlth-ipad-sidebar-history")

            sidebarAction("ATHLTH Coach", symbol: "sparkles",
                          selected: selection == .coach &&
                               libraryPage == nil && sidebarPage == nil) {
                openStudio(.coach)
            }
            .keyboardShortcut("8", modifiers: [.command])
        }.frame(maxWidth: .infinity, alignment: .leading))
    }

    private func sidebarAction(
        _ title: String,
        symbol: String,
        selected: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 17))
                    .frame(width: 24)
                Text(title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? ink : ink.opacity(0.78))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.white)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var sidebarProfileRow: some View {
        Button {
            openSidebarPage(.profile)
        } label: {
            HStack(spacing: 11) {
                Group {
                    if let avatarURL = session.profile.avatarURL {
                        ATHLTHStorageImage(url: avatarURL, maxPixelSize: 140) { phase in
                            if case .success(let image) = phase {
                                image.resizable().scaledToFill()
                            } else {
                                profileFallback
                            }
                        }
                    } else {
                        profileFallback
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text(session.profile.displayName.isEmpty
                         ? "ATHLTH" : session.profile.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.leading)
                    Text(session.profile.username.isEmpty
                         ? ATHLTHLocalization.choose(english: "My profile", norwegian: "Min profil")
                         : "@\(session.profile.username)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(gold)
                    .frame(width: 28, height: 28)
                    .background(ATHLTHStudioStyle.paper, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 74)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Use the same uninterrupted canvas as the sidebar. The full
            // footer row remains one accessible, tappable button.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: "Open my ATHLTH profile",
            norwegian: "Åpne ATHLTH-profilen min"
        ))
        .accessibilityAddTraits(sidebarPage == .profile ? .isSelected : [])
        .accessibilityIdentifier("athlth-ipad-profile-footer")
    }

    @ViewBuilder private var profileFallback: some View {
        #if targetEnvironment(simulator)
        if let demo = ATHLTHStoreDemo.avatar(for: session.profile.userID) {
            Image(uiImage: demo).resizable().scaledToFill()
        } else {
            profileSymbol
        }
        #else
        profileSymbol
        #endif
    }

    private var profileSymbol: some View {
        Circle()
            .fill(ATHLTHStudioStyle.paper)
            .overlay {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(gold)
            }
    }

    private var trainingLibraryShortcut: some View {
        VStack(spacing: 1) {
            HStack(spacing: 0) {
                Button {
                    openLibrary(.overview)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Training library", norwegian: "Treningsbibliotek"
                    ), systemImage: "books.vertical")
                        .font(.subheadline)
                        .foregroundStyle(libraryPage == .overview ? gold : ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-ipad-training-library-open")
                .keyboardShortcut("4", modifiers: [.command])

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        libraryExpanded.toggle()
                    }
                } label: {
                    Image(systemName: libraryExpanded ? "chevron.up" : "chevron.down")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Expand personal library",
                    norwegian: "Vis snarveier til mitt bibliotek"
                ))
                .accessibilityIdentifier("athlth-ipad-library-expand")
            }
            if libraryExpanded {
                libraryLink(.exercises, "Exercises", "Øvelser", symbol: "dumbbell")
                libraryLink(.routes, ATHLTHLocalization.choose(english: "Routes", norwegian: "Ruter"), "Ruter", symbol: "map")
                libraryLink(.trainingPlans, ATHLTHLocalization.choose(english: "Training plans", norwegian: "Treningsplaner"), "Treningsplaner", symbol: "calendar")
                libraryLink(.workouts, "Workouts", "Treningsøkter", symbol: "bookmark")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 5)
        .contextMenu {
            Button {
                openStudio(.explore)
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: "Explore", norwegian: "Utforsk"
                ), systemImage: "map.fill")
            }
        }
    }

    private func libraryLink(
        _ section: ATHLTHPersonalLibrarySection,
        _ english: String,
        _ norwegian: String,
        symbol: String
    ) -> some View {
        Button {
            openPersonalLibrary(section)
        } label: {
            Label(ATHLTHLocalization.choose(english: english, norwegian: norwegian),
                  systemImage: symbol)
                .font(.subheadline)
                .foregroundStyle(
                    libraryPage == section.studioLibraryPage
                        ? gold : ink.opacity(0.77)
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 44)
                .background {
                    if libraryPage == section.studioLibraryPage {
                        RoundedRectangle(cornerRadius: 11)
                            .fill(Color.white.opacity(0.92))
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(
            libraryPage == section.studioLibraryPage ? .isSelected : []
        )
        .accessibilityIdentifier(
            "athlth-ipad-sidebar-library-\(section.rawValue)"
        )
    }

    private func resetDetailNavigation(force: Bool = false) {
        // Catalog cards use NavigationLink(destination:) and therefore may
        // leave the explicit NavigationPath empty while a detail is visible.
        // A deliberate sidebar tap must always replace that entire detail
        // stack, including a pushed catalog training-plan screen.
        guard force || !detailNavigationPath.isEmpty else { return }
        // An empty path does not trigger onChange, so a saved deep path could
        // otherwise be restored on returning from the background after the
        // user deliberately selected a different sidebar destination.
        savedDetailPath = nil
        savedDetailPathAccount = ""
        detailNavigationPath = NavigationPath()
        detailNavigationIdentity = UUID()
    }

    private func openLibrary(_ page: ATHLTHStudioLibraryPage) {
        clearWeekInspectorIfNeeded()
        libraryExpanded = true
        focusedPlanningDate = nil
        resetDetailNavigation(force: true)
        sidebarPage = nil
        libraryPage = page
        // The library-page observer temporarily collapses Studio's sidebar
        // on entry to a category, and restores the user's preference on exit.
    }

    private func openPersonalLibrary(_ section: ATHLTHPersonalLibrarySection) {
        openLibrary(section.studioLibraryPage)
    }

    private func openSidebarPage(_ destination: ATHLTHSideMenuDestination) {
        if destination == .community {
            openStudio(.community)
            return
        }
        clearWeekInspectorIfNeeded()
        focusedPlanningDate = nil
        resetDetailNavigation(force: true)
        libraryPage = nil
        sidebarPage = destination
        // The user controls the sidebar independently of opened pages.
    }

    private func returnFromSidebarPage() {
        resetDetailNavigation(force: true)
        libraryPage = nil
        sidebarPage = nil
        // Exiting a focused library restores the previous Studio sidebar preference.
    }

    /// The native Studio destination keeps the sidebar visible; only
    /// workout setup/live editors take over the full screen.
    private func openTrainToday() {
        openStudio(.train)
    }

    private func openStudio(_ destination: ATHLTHStudioDestination) {
        clearWeekInspectorIfNeeded()
        // Even a repeated Home or Plan Studio tap must return from an
        // implicit NavigationLink, not leave the old detail card above it.
        // Never reset this stack on scene activation: only explicit routing.
        resetDetailNavigation(force: true)
        libraryPage = nil
        sidebarPage = nil
        if destination == .overview {
            // A tap on the already-selected Home item is still a real
            // navigation request. Reset any inline planner focus and force
            // the dashboard to become the visible detail root again.
            focusedPlanningDate = nil
            showingInspector = false
            homeScrollRequest &+= 1
        }
        selection = destination
        savedDestination = destination.rawValue
        // The sidebar width/visibility remains completely user-controlled.
    }

    private func openCommunity(_ tab: ATHLTHCommunityMainTab) {
        communityTab = tab
        openStudio(.community)
    }

    @inline(never)
    private func makeStudioPage() -> AnyView {
        switch selection {
        case .overview: return makeOverviewPage()
        case .train: return makeTrainPage()
        case .planner: return makePlannerPage()
        case .insights: return makeInsightsPage()
        case .history: return makeHistoryPage()
        case .explore: return makeExplorePage()
        case .community: return makeCommunityPage()
        case .coach: return makeCoachPage()
        case .settings: return makeSettingsPage()
        }
    }

    @inline(never)
    private func makeOverviewPage() -> AnyView {
        // Capture the large Studio view value once in a heap-owned relay.
        // Capturing it independently in every dashboard callback can create
        // an enormous optimized ARM64 stack frame (build 154's crash).
        StudioPageActions(root: self).makePage()
    }

    @MainActor
    private final class StudioPageActions {
        private let root: ATHLTHiPadStudioRootView

        init(root: ATHLTHiPadStudioRootView) {
            self.root = root
        }

        @inline(never)
        func makePage() -> AnyView {
            AnyView(ATHLTHStudioEditorialDashboardView(
                onInspect: { self.root.inspect($0) },
                onOpenPlanner: { self.root.openStudio(.planner) },
                onOpenPlanSync: { self.root.showingPlanSync = true },
                onOpenInsights: { self.root.openStudio(.insights) },
                onOpenSettings: { self.root.openStudio(.settings) },
                onOpenCommunity: { self.root.openCommunity($0) },
                onOpenClubs: { self.root.openSidebarPage(.clubs) },
                onOpenCompetition: { self.root.openSidebarPage(.arena) },
                onOpenTrainTogether: { self.root.openSidebarPage(.trainTogether) },
                onOpenWorkoutLibrary: { self.root.openPersonalLibrary(.workouts) },
                onOpenCoach: { self.root.openStudio(.coach) },
                onOpenNotifications: { self.root.openSidebarPage(.notifications) },
                onOpenWorkout: { entry in
                    if entry.planID != nil { self.root.selectedCalendarPlanOverview = entry }
                    else { self.root.selectedStandaloneWorkout = entry.workout }
                },
                onStartWorkout: { self.root.openStudioWorkoutStart($0) },
                onSendToWatch: { self.root.relayStudioWorkout($0, device: .appleWatch) },
                onStartAfter: { entry, seconds in
                    guard let planID = entry.planID else { return }
                    self.root.trainRequest = .startPlannedWorkoutAfter(
                        planID: planID, workoutID: entry.workout.id,
                        seconds: seconds
                    )
                    self.root.showingTrain = true
                },
                focusedPlanningDate: root.$focusedPlanningDate,
                selectedDate: root.$selectedHomeWeekDate,
                scrollToTopRequest: root.homeScrollRequest
            ))
        }

        @inline(never)
        func makeTrainPage() -> AnyView {
            AnyView(ATHLTHTrainView(
                navigationRequest: .constant(nil),
                isActive: true,
                deferInitialDashboard: true,
                studioLanding: true,
                onStudioPlanWorkout: {
                    self.root.openStudio(.overview)
                    self.root.planFromWeekDay(.now)
                },
                onStudioTrainTogether: { self.root.openSidebarPage(.trainTogether) }
            )
            .environment(\.athlthStudioFullscreenEditing, true)
            .athlthStablePresentationBoundary())
        }

        @inline(never)
        func makePlannerPage() -> AnyView {
            AnyView(ATHLTHStudioPlannerView(
                onStartWorkout: { planID, workoutID in
                    self.root.trainRequest = .startPlannedWorkout(planID: planID, workoutID: workoutID)
                    self.root.showingTrain = true
                },
                onSendToWatch: { planID, workoutID in
                    self.root.trainRequest = .sendPlannedWorkoutToWatch(planID: planID, workoutID: workoutID)
                    self.root.showingTrain = true
                },
                onStartAfter: { planID, workoutID, seconds in
                    self.root.trainRequest = .startPlannedWorkoutAfter(planID: planID, workoutID: workoutID, seconds: seconds)
                    self.root.showingTrain = true
                },
                onOpenCoach: { self.root.openStudio(.coach) }
            ))
        }

        @inline(never)
        func makeInsightsPage() -> AnyView {
            AnyView(ATHLTHStudioInsightsView(onOpenCoach: { self.root.openStudio(.coach) }))
        }

        @inline(never)
        func makeHistoryPage() -> AnyView {
            AnyView(ATHLTHStudioHistoryView(onInspect: { self.root.inspect($0) }))
        }
    }

    @inline(never)
    private func makeTrainPage() -> AnyView {
        StudioPageActions(root: self).makeTrainPage()
    }

    @inline(never)
    private func makePlannerPage() -> AnyView {
        StudioPageActions(root: self).makePlannerPage()
    }

    @inline(never)
    private func makeInsightsPage() -> AnyView {
        StudioPageActions(root: self).makeInsightsPage()
    }

    @inline(never)
    private func makeHistoryPage() -> AnyView {
        StudioPageActions(root: self).makeHistoryPage()
    }

    @inline(never)
    private func makeExplorePage() -> AnyView {
        // Same map, filters, previews and workout actions as iPhone;
        // Studio supplies the existing detail navigation stack.
        return AnyView(ATHLTHExploreView(embeddedInStudio: true)
            .environment(\.athlthStudioFullscreenEditing, true)
            .accessibilityIdentifier("athlth-ipad-shared-explore"))
    }

    @inline(never)
    private func makeCommunityPage() -> AnyView {
        return AnyView(ATHLTHCommunityV5View(initialTab: communityTab)
            .id(communityTab))
    }

    @inline(never)
    private func makeCoachPage() -> AnyView {
        return AnyView(ATHLTHiPadCoachWorkspaceView())
    }

    @inline(never)
    private func makeSettingsPage() -> AnyView {
        return AnyView(ATHLTHSettingsView())
    }

    /// iPad scene restoration is intentionally per-window. A signed-out or
    /// newly authenticated athlete must not inherit the previous athlete's
    /// workout inspector, plan sheet or pending live navigation request.
    private func checkpointDetailPathIfPossible() {
        guard session.signedIn, scenePhase == .active,
              didRestoreStudioScene else { return }
        savedDetailPathAccount = session.profile.userID.uuidString
        savedDetailPath = detailNavigationPath.codable.flatMap {
            try? JSONEncoder().encode($0)
        }
    }

    private func restoreDetailPathIfNeeded() {
        guard session.signedIn,
              detailNavigationPath.isEmpty,
              savedDetailPathAccount == session.profile.userID.uuidString,
              let bytes = savedDetailPath,
              let restored = try? JSONDecoder().decode(
                NavigationPath.CodableRepresentation.self, from: bytes
              ) else { return }
        detailNavigationPath = NavigationPath(restored)
    }

    private func clearAccountBoundStudioSelection() {
        savedDetailPath = nil
        savedDetailPathAccount = ""
        showingInspector = false
        showingWorkoutDetail = false
        inspectedWeekDate = nil
        selectedWorkout = nil
        recordedSummaryDestination = nil
        pendingRecordedSummary = nil
        pendingWeekTrainLaunch = false
        pendingWeekStandaloneWorkout = nil
        pendingWeekPlanOverview = nil
        selectedCalendarPlanOverview = nil
        pendingCalendarPlanDetail = false
        pendingCalendarPlanStart = nil
        pendingCalendarPlanResume = nil
        pendingStandaloneStart = nil
        pendingStandaloneResume = nil
        selectedStandaloneWorkout = nil
        studioStartChoice = nil
        pendingStudioStart = nil
        studioLocalLaunch = nil
        studioLaunchInProgress = false
        studioLaunchError = nil
        studioLastRelayAt = .distantPast
        showingTrain = false
        trainRequest = nil
        focusedPlanningDate = nil
        showingPlanSync = false
        showingPresentation = false
        resetDetailNavigation(force: true)
        libraryPage = nil
        sidebarPage = nil
        selection = .overview
        savedDestination = ATHLTHStudioDestination.overview.rawValue
        savedLibraryPage = ""
        savedSidebarPage = ""
        savedCommunityTab = ATHLTHCommunityMainTab.overview.rawValue
        savedHomeDayEpoch = 0
        selectedHomeWeekDate = .now
    }

    /// Keep this launcher on the original session identity and never start
    /// two recorders. iPad can execute the existing manual structured player;
    /// measured phone/Watch sessions are handed off through the existing relay.
    private func localStudioRecipe(_ workout: PlannedSession) -> PlannedSession? {
        guard workout.kind != .running, workout.kind != .walking,
              !workout.resolvedWorkoutBlocks.contains(where: { $0.kind == .run && !$0.isActiveRecovery })
        else { return nil }
        if workout.isStructuredWorkout { return workout }
        return ATHLTHUnifiedWorkout.timedNonCardioProjection(from: workout)
    }

    private func canRelayStudioWorkout(
        _ item: ATHLTHStudioSchedule.Occurrence, device: WorkoutCaptureDevice
    ) -> Bool {
        let workout = item.workout
        let route = ATHLTHPlannedWorkoutCaptureRoute.resolve(workout, device: device)
        switch workout.kind {
        case .strength:
            return device == .iPhone
                ? (route == .phoneStrength || route == .phoneStructuredManual || route == .phoneHybridStrength)
                : (route == .watchStrength || route == .watchHybridStrength)
        case .running, .walking:
            return device == .iPhone ? route == .phoneEndurance : route == .watchEndurance
        default:
            return false
        }
    }

    private func openStudioWorkoutStart(_ item: ATHLTHStudioSchedule.Occurrence) {
        guard !studioLaunchInProgress else { return }
        if ATHLTHStudioSharedWorkoutStatus.isShared(item.workout), item.planID == nil {
            selectedStandaloneWorkout = item.workout
            return
        }
        guard localStudioRecipe(item.workout) != nil ||
              canRelayStudioWorkout(item, device: .iPhone) ||
              canRelayStudioWorkout(item, device: .appleWatch) else {
            // Unsupported activities retain their original detail path.
            if let planID = item.planID {
                trainRequest = .workout(planID: planID, workoutID: item.workout.id)
                showingTrain = true
            } else {
                selectedStandaloneWorkout = item.workout
            }
            return
        }
        pendingStudioStart = nil
        studioStartChoice = item
    }

    private func performPendingStudioStart() {
        guard let action = pendingStudioStart else { return }
        pendingStudioStart = nil
        switch action {
        case .local(let item): startLocalStudioWorkout(item)
        case .relay(let item, let device): relayStudioWorkout(item, device: device)
        }
    }

    private func studioDevicePicker(_ item: ATHLTHStudioSchedule.Occurrence) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(item.workout.title)
                        .font(.system(size: 25, weight: .semibold, design: .serif))
                        .foregroundStyle(ink)
                    Text(ATHLTHLocalization.choose(
                        english: "Choose the device that records your workout.",
                        norwegian: "Velg enheten som skal registrere treningen."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    if localStudioRecipe(item.workout) != nil {
                        studioDeviceRow(
                            title: ATHLTHLocalization.choose(english: "This iPad", norwegian: "Denne iPaden"),
                            subtitle: ATHLTHLocalization.choose(english: "Manual workout · no sensor recording", norwegian: "Manuell økt · uten sensormålinger"),
                            symbol: "ipad.landscape", enabled: true
                        ) {
                            pendingStudioStart = .local(item)
                            studioStartChoice = nil
                        }
                    }
                    if registeredPhone.status == .registered {
                        if canRelayStudioWorkout(item, device: .iPhone) {
                            studioDeviceRow(
                                title: "iPhone",
                                subtitle: registeredPhone.phoneOnline
                                    ? ATHLTHLocalization.choose(english: "Recently connected", norwegian: "Nylig tilkoblet")
                                    : ATHLTHLocalization.choose(english: "Registered · open ATHLTH on iPhone", norwegian: "Registrert · åpne ATHLTH på iPhone"),
                                symbol: "iphone", enabled: true
                            ) {
                                pendingStudioStart = .relay(item, .iPhone)
                                studioStartChoice = nil
                            }
                        }
                        if canRelayStudioWorkout(item, device: .appleWatch), registeredPhone.watchAvailable {
                            studioDeviceRow(
                                title: "Apple Watch",
                                subtitle: registeredPhone.watchReachable
                                    ? ATHLTHLocalization.choose(english: "Connected · via iPhone", norwegian: "Tilkoblet · via iPhone")
                                    : ATHLTHLocalization.choose(english: "Paired · open ATHLTH on Watch", norwegian: "Paret · åpne ATHLTH på klokken"),
                                symbol: "applewatch", enabled: true
                            ) {
                                pendingStudioStart = .relay(item, .appleWatch)
                                studioStartChoice = nil
                            }
                        } else if canRelayStudioWorkout(item, device: .appleWatch), !registeredPhone.phoneOnline {
                            Text(ATHLTHLocalization.choose(
                                english: "Open ATHLTH on iPhone to verify Apple Watch availability.",
                                norwegian: "Åpne ATHLTH på iPhone for å sjekke om Apple Watch er tilgjengelig."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else if registeredPhone.status == .checking {
                        ProgressView(ATHLTHLocalization.choose(english: "Checking registered devices…", norwegian: "Sjekker registrerte enheter…"))
                    } else {
                        Text(registeredPhone.status == .notRegistered
                             ? ATHLTHLocalization.choose(english: "No recent iPhone registration on this account.", norwegian: "Ingen nylig registrert iPhone på denne kontoen.")
                             : ATHLTHLocalization.choose(english: "Could not verify devices. Try again.", norwegian: "Kunne ikke bekrefte enhetene. Prøv igjen."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button(ATHLTHLocalization.choose(english: "Refresh devices", norwegian: "Oppdater enheter")) {
                            Task { await registeredPhone.refresh(for: session.profile.userID) }
                        }
                    }
                }
                .padding(22)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .background(canvas)
            .navigationTitle(ATHLTHLocalization.choose(english: "Start training", norwegian: "Start trening"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) {
                        pendingStudioStart = nil
                        studioStartChoice = nil
                    }
                }
            }
            .task(id: scenePhase == .active ? session.profile.userID : nil) {
                guard scenePhase == .active else { return }
                let account = session.profile.userID
                while !Task.isCancelled && session.profile.userID == account {
                    await registeredPhone.refresh(for: account)
                    do { try await Task.sleep(for: .seconds(8)) } catch { break }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func studioDeviceRow(title: String, subtitle: String, symbol: String,
                                 enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(gold)
                    .frame(width: 44, height: 44)
                    .background(gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(ink)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(gold)
            }
            .padding(12)
            .background(.white, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func checkedStudioWorkout(_ item: ATHLTHStudioSchedule.Occurrence) -> PlannedSession? {
        let workout: PlannedSession?
        if let planID = item.planID {
            workout = session.trainingPlan(withID: planID)?
                .weeks.flatMap(\.days).flatMap(\.sessions)
                .first(where: { $0.id == item.workout.id })
        } else {
            workout = session.standalonePlannedSessions.first(where: { $0.id == item.workout.id })
        }
        guard let workout, session.signedIn, !workout.isExplicitRestDay,
              workout.cancelledAt == nil,
              session.recordedTimes(for: workout.id)?.endedAt == nil,
              !strengthWorkout.workoutHistory.contains(where: {
                  $0.isFinished && $0.plannedSessionID == workout.id
              }),
              !(item.planID.map { id in
                  session.isPlanSessionSkipped(planID: id, sessionID: workout.id) ||
                  session.isPlanSessionCompleted(
                      planID: id, sessionID: workout.id,
                      healthWorkouts: health.workouts, strengthHistory: strengthWorkout.workoutHistory
                  )
              } ?? false),
              !ATHLTHUniversalWorkoutAdmission.isOccupied(
                  phone: phoneWorkout, strength: strengthWorkout,
                  remoteWatchActive: watchConnection.hasActiveWatchWorkout
              ),
              !(ATHLTHCrossDeviceWorkoutStore.shared.remotePresence.map {
                  $0.expiresAt > Date()
              } ?? false),
              !studioLaunchInProgress,
              Date().timeIntervalSince(studioLastRelayAt) >= 20
        else {
            studioLaunchError = ATHLTHLocalization.choose(
                english: "The workout is unavailable or another workout is already active or starting.",
                norwegian: "Økten er ikke tilgjengelig, eller en annen økt pågår eller er i ferd med å starte."
            )
            return nil
        }
        return workout
    }

    private func startLocalStudioWorkout(_ item: ATHLTHStudioSchedule.Occurrence) {
        if item.planID == nil, ATHLTHStudioSharedWorkoutStatus.isShared(item.workout) {
            selectedStandaloneWorkout = item.workout
            return
        }
        guard let workout = checkedStudioWorkout(item),
              let recipe = localStudioRecipe(workout) else { return }
        studioLocalLaunch = StudioLocalLaunch(workout: recipe, planID: item.planID)
    }

    private func relayStudioWorkout(
        _ item: ATHLTHStudioSchedule.Occurrence, device: WorkoutCaptureDevice
    ) {
        // Send to Watch and context-menu entry points must open the lobby too.
        if item.planID == nil, ATHLTHStudioSharedWorkoutStatus.isShared(item.workout) {
            selectedStandaloneWorkout = item.workout
            return
        }
        guard canRelayStudioWorkout(item, device: device) else {
            studioLaunchError = ATHLTHLocalization.choose(
                english: "This device does not support this workout.", norwegian: "Denne enheten støtter ikke denne økten."
            )
            return
        }
        guard let workout = checkedStudioWorkout(item) else { return }
        studioLaunchInProgress = true
        let account = session.profile.userID
        Task { @MainActor in
            defer { if account == session.profile.userID { studioLaunchInProgress = false } }
            do {
                if workout.kind == .strength {
                    var advanced = StrengthAdvancedConfiguration.savedDefaults()
                    if let playlist = workout.spotifyPlaylist {
                        advanced.spotifyPlaylist = playlist
                        advanced.spotifyAutoplay = workout.spotifyAutoplayOnStart ?? false
                    }
                    _ = try await WorkoutLaunchCoordinator.startStrength(
                        workout: workout, captureDevice: device,
                        trackingMode: .advanced, selectedFriends: [],
                        audioCoach: workout.audioCoachConfiguration ?? advanced.audioCoach.watchConfiguration,
                        advancedConfiguration: advanced, session: session,
                        settings: settings, social: social, strengthWorkout: strengthWorkout,
                        watchConnection: watchConnection, spotify: spotify
                    )
                } else {
                    let launchID = try ATHLTHWorkoutRecordingArbiter.reserveLaunch()
                    defer { ATHLTHWorkoutRecordingArbiter.releaseLaunch(launchID) }
                    let environment = RunEnvironment.forPlannedSession(workout)
                    let route = environment == .treadmill ? nil :
                        PlannedWorkoutWatchBuilder.route(for: workout, routes: session.savedRoutes)
                    if workout.routeID != nil && route == nil && environment != .treadmill {
                        throw NSError(domain: "ATHLTH.StudioStart", code: 1,
                                      userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(
                                        english: "The planned route is missing.", norwegian: "Den planlagte ruten mangler.")])
                    }
                    var envelope = WorkoutDeviceRelayEnvelope(
                        kind: workout.kind == .running ? .run : .walk,
                        target: WorkoutDeviceRelayTarget(captureDevice: device),
                        workoutPayload: SocialWorkoutInvitePayload(
                            workout: workout, route: route, routeAlerts: workout.routeAlertConfiguration
                        ),
                        watchAudioCoach: PlannedWorkoutWatchBuilder.audioCoachConfiguration(
                            for: workout, selectedRoute: route,
                            defaultConfiguration: settings.audioCoachConfiguration(
                                enabled: settings.audioCoachEnabledByDefault)
                        ),
                        ghostTargetDurationSeconds: workout.ghostTargetDurationSeconds,
                        ghostUpdates: workout.ghostUpdates,
                        runEnvironment: environment,
                        spotifyPlaylist: workout.spotifyPlaylist,
                        spotifyAutoplay: workout.spotifyAutoplayOnStart ?? false,
                        gearIDs: workout.gearIDs ?? []
                    )
                    envelope.simplePresentation = !settings.resolvedAdvancedSetup(
                        for: workout.kind == .walking ? .walking : .running)
                    if let planID = item.planID {
                        envelope.plannedPlanID = planID
                        envelope.plannedSessionID = workout.id
                    } else {
                        envelope.version = 2
                        envelope.standaloneSessionID = workout.id
                    }
                    try await WorkoutDeviceRelayStore.shared.enqueue(envelope)
                }
                if account == session.profile.userID { studioLastRelayAt = Date() }
            } catch {
                if account == session.profile.userID { studioLaunchError = error.localizedDescription }
            }
        }
    }

    /// Only the approved lobby invokes this path. The paired iPhone repeats
    /// authorization using the current server revision before any recording.
    private func relayApprovedStudioSharedWorkout(workoutID: UUID, device: WorkoutCaptureDevice) {
        guard !studioLaunchInProgress, session.signedIn,
              let workout = session.standalonePlannedSessions.first(where: { $0.id == workoutID }),
              workout.cancelledAt == nil, !workout.isExplicitRestDay,
              session.recordedTimes(for: workout.id)?.endedAt == nil,
              ATHLTHStudioSharedWorkoutStatus.isShared(workout) else { return }
        let kind: WorkoutDeviceRelayKind
        switch workout.kind {
        case .running: kind = .run
        case .walking: kind = .walk
        case .strength: kind = .strength
        default:
            studioLaunchError = ATHLTHLocalization.choose(
                english: "Open this activity on iPhone to start it.",
                norwegian: "Åpne denne aktiviteten på iPhone for å starte.")
            return
        }
        let account = session.profile.userID
        let source = workout.sharedSourceSessionID ?? workout.id
        let lobbyID = social.currentJoinedWorkoutSessionID
        studioLaunchInProgress = true
        Task { @MainActor in
            defer { if account == session.profile.userID { studioLaunchInProgress = false } }
            do {
                // Relay a sanitized reference, never another participant's
                // target. The receiver resolves its own current recipe.
                var envelope = WorkoutDeviceRelayEnvelope(
                    kind: kind, target: WorkoutDeviceRelayTarget(captureDevice: device),
                    workoutPayload: SocialWorkoutInvitePayload(workout: TrainTogetherLiveDraftStore.invitationSnapshot(workout)),
                    watchAudioCoach: nil, ghostTargetDurationSeconds: nil, ghostUpdates: nil,
                    spotifyPlaylist: nil, spotifyAutoplay: false, gearIDs: [])
                if kind == .run || kind == .walk {
                    envelope.simplePresentation = !settings.resolvedAdvancedSetup(
                        for: kind == .walk ? .walking : .running)
                }
                envelope.version = 3
                envelope.standaloneSessionID = workout.id
                envelope.sharedLobbySourceID = source
                envelope.sharedLobbySessionID = lobbyID
                guard session.profile.userID == account else { return }
                try await WorkoutDeviceRelayStore.shared.enqueue(envelope)
                if session.profile.userID == account {
                    studioLastRelayAt = Date()
                    selectedStandaloneWorkout = nil
                }
            } catch {
                if account == session.profile.userID { studioLaunchError = error.localizedDescription }
            }
        }
    }

    private func clearWeekInspectorIfNeeded() {
        guard inspectedWeekDate != nil || showingWorkoutDetail else { return }
        showingWorkoutDetail = false
        inspectedWeekDate = nil
        selectedWorkout = nil
    }

    private func inspectRecordedFromWeek(_ workout: WorkoutSummary) {
        pendingRecordedSummary = workout
        showingWorkoutDetail = false
    }

    private func studioCalendarPlanOverview(_ item: ATHLTHStudioSchedule.Occurrence) -> some View {
        let workout = item.planID.flatMap { session.trainingPlan(withID: $0) }?.weeks.flatMap(\.days).flatMap(\.sessions).first { $0.id == item.workout.id } ?? item.workout
        let completed = session.recordedTimes(for: workout.id)?.endedAt != nil || (item.planID.map { session.isPlanSessionCompleted(planID: $0, sessionID: workout.id, healthWorkouts: health.workouts, strengthHistory: strengthWorkout.workoutHistory) } ?? false)
        let cancelled = workout.cancelledAt != nil || (item.planID.map { session.isPlanSessionSkipped(planID: $0, sessionID: workout.id) } ?? false)
        return HomeDailyRecommendedWorkoutSheet(workout: workout, isPlanWorkout: true, canStartWithWatch: false,
            onOpenPlannedWorkout: {
                guard let planID = item.planID else { return }
                trainRequest = .workout(planID: planID, workoutID: workout.id)
                pendingCalendarPlanDetail = true
                selectedCalendarPlanOverview = nil
            }, onStartOnPhone: {}, onStartOnWatch: {}, isCalendarWorkout: true,
            canStart: session.signedIn && !completed && !cancelled && !workout.isExplicitRestDay && session.recordedTimes(for: workout.id) == nil,
            isCancelled: cancelled, isCompleted: completed,
            onResume: !completed && !cancelled && ATHLTHStructuredCaptureAdmission.activeWorkoutID == workout.id ? {
                pendingCalendarPlanResume = item
                selectedCalendarPlanOverview = nil
            } : nil,
            onChooseDevice: {
                pendingCalendarPlanStart = item
                selectedCalendarPlanOverview = nil
            }, calendarPlanID: item.planID)
    }

    private func openWeekWorkout(
        _ item: ATHLTHStudioSchedule.Occurrence,
        start: Bool
    ) {
        if item.planID != nil && !start {
            pendingWeekPlanOverview = item
            showingWorkoutDetail = false
        } else if let planID = item.planID {
            trainRequest = start
                ? .startPlannedWorkout(
                    planID: planID, workoutID: item.workout.id
                )
                : .workout(
                    planID: planID, workoutID: item.workout.id
                )
            pendingWeekTrainLaunch = true
            showingWorkoutDetail = false
        } else {
            pendingWeekStandaloneWorkout = item.workout
            showingWorkoutDetail = false
        }
    }

    private func sendWeekWorkoutToWatch(
        _ item: ATHLTHStudioSchedule.Occurrence
    ) {
        guard let planID = item.planID else { return }
        trainRequest = .sendPlannedWorkoutToWatch(
            planID: planID, workoutID: item.workout.id
        )
        pendingWeekTrainLaunch = true
        showingWorkoutDetail = false
    }

    private func planFromWeekDay(_ date: Date) {
        showingWorkoutDetail = false
        focusedPlanningDate = Calendar.current.startOfDay(for: date)
    }

    private func resolvedRecordedSummary(_ workout: WorkoutSummary) -> SocialPublishableWorkout {
        if let log = strengthWorkout.workoutHistory.first(where: {
            $0.isFinished && ($0.id == workout.id || $0.healthMetrics.healthKitWorkoutUUID == workout.id)
        }) {
            return SocialPublishableWorkout(strengthWorkout: log)
        }
        return SocialPublishableWorkout(summary: workout)
    }

    private func inspect(_ workout: WorkoutSummary) {
        inspectedWeekDate = nil
        recordedSummaryDestination = workout
    }
}


/// iPad Coach keeps both recovery and planned strength progression in the
/// main Studio column. It reuses the same plan IDs, stores and approval flow
/// as iPhone; no duplicate recommendation algorithm or modal-only entry.
private struct ATHLTHiPadCoachWorkspaceView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @SceneStorage("athlth.ipad.coach.selectedSection")
    private var selectedSection = "recovery"
    @SceneStorage("athlth.ipad.coach.selectedPlanID")
    private var selectedPlanID = ""
    @State private var adaptationPlanID: UUID?

    private var selectedPlan: TrainingPlan? {
        session.trainingPlans.first { $0.id.uuidString == selectedPlanID }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.title3)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text("ATHLTH Coach")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)

                Spacer(minLength: 12)

                Picker(tr("ATHLTH Coach view", "Coach-visning"), selection: $selectedSection) {
                    Text(tr("Recovery", "Restitusjon")).tag("recovery")
                    Text(tr("Strength progression", "Styrkeprogresjon"))
                        .tag("progression")
                    Text(tr("Adapt plan", "Tilpass plan")).tag("adaptation")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 440)
                .accessibilityIdentifier("athlth-ipad-coach-section")
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .background(ATHLTHPlanDesign.surface)

            Divider().opacity(0.4)

            if selectedSection == "adaptation" {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(tr("Adapt your training plan", "Tilpass treningsplanen"))
                            .font(.title2.weight(.semibold))
                        Text(tr("Review suggestions before applying any changes. Your existing plan stays unchanged until you approve.", "Se gjennom forslag før du godkjenner endringer. Planen forblir uendret frem til du godkjenner."))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if session.trainingPlans.isEmpty {
                            ContentUnavailableView(tr("No training plans", "Ingen treningsplaner"), systemImage: "calendar")
                        }
                        ForEach(session.trainingPlans) { plan in
                            Button {
                                adaptationPlanID = plan.id
                            } label: {
                                HStack {
                                    Label(plan.title, systemImage: "calendar")
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                }.padding(16)
                                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
                            }.buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: 780, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(22)
                }
            } else if selectedSection == "progression" {
                if let selectedPlan {
                    HStack {
                        Button {
                            selectedPlanID = ""
                        } label: {
                            Label(
                                tr("All training plans", "Alle treningsplaner"),
                                systemImage: "chevron.left"
                            )
                            .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Spacer()
                        Text(selectedPlan.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)

                    ATHLTHTrainProgressionCoachView(
                        planID: selectedPlan.id,
                        showsCloseButton: false
                    )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("athlth-ipad-coach-strength-progression")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(tr("Progression in your plans",
                                    "Progresjon i treningsplanene dine"))
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            Text(tr(
                                "ATHLTH Coach reviews your actual strength history. Suggestions remain optional and require your approval.",
                                "ATHLTH Coach vurderer gjennomført styrketrening. Forslag er valgfrie og krever din godkjenning."
                            ))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

                            if session.trainingPlans.isEmpty {
                                ContentUnavailableView(
                                    tr("No training plans", "Ingen treningsplaner"),
                                    systemImage: "calendar.badge.plus",
                                    description: Text(tr(
                                        "Create a training plan to review progression.",
                                        "Opprett en treningsplan for å vurdere progresjon."
                                    ))
                                )
                            } else {
                                ForEach(session.trainingPlans) { plan in
                                    Button {
                                        selectedPlanID = plan.id.uuidString
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: "dumbbell")
                                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(plan.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                                Text(tr("Review ATHLTH Coach suggestions",
                                                        "Se forslag fra ATHLTH Coach"))
                                                    .font(.caption)
                                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                        }
                                        .padding(16)
                                        .background(
                                            ATHLTHPlanDesign.surface,
                                            in: RoundedRectangle(cornerRadius: 16)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier(
                                        "athlth-ipad-coach-plan-\(plan.id.uuidString)"
                                    )
                                }
                            }
                        }
                        .frame(maxWidth: 780, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(22)
                    }
                }
            } else {
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        RecoveryCoachInboxDestinationView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if ATHLTHStudioWorkspaceLayout.usesDetailRail(width: geometry.size.width, accessibility: dynamicTypeSize.isAccessibilitySize) &&
                            session.signedIn && session.hasPaidAccess {
                            Divider()
                            coachPlanRail
                                .frame(width: min(330, geometry.size.width * 0.34))
                        }
                    }
                }
            }
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .accessibilityIdentifier("athlth-ipad-coach-workspace")
        .sheet(isPresented: Binding(get: { adaptationPlanID != nil }, set: { if !$0 { adaptationPlanID = nil } })) {
            if let id = adaptationPlanID, session.signedIn, session.trainingPlan(withID: id) != nil {
                CoachPlanAdaptationView(planID: id)
                    .presentationSizing(.page)
                    .presentationDetents([.large])
            }
        }
        .onChange(of: session.profile.userID) { _, _ in
            selectedPlanID = ""
            adaptationPlanID = nil
        }
        .onChange(of: session.signedIn) { _, signedIn in
            if !signedIn { selectedPlanID = ""; adaptationPlanID = nil }
        }
    }

    private var coachPlanRail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("Training plans", "Treningsplaner"))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(tr("Choose a plan to review or adapt. Suggestions require your approval.", "Velg en plan for å vurdere progresjon eller tilpasning. Du må godkjenne forslagene."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if session.trainingPlans.isEmpty {
                    ContentUnavailableView(tr("No training plans", "Ingen treningsplaner"), systemImage: "calendar")
                }
                ForEach(session.trainingPlans) { plan in
                    VStack(alignment: .leading, spacing: 8) {
                        Label(plan.title, systemImage: "calendar")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Button {
                            selectedPlanID = plan.id.uuidString
                            selectedSection = "progression"
                        } label: {
                            Label(tr("Review progression", "Se progresjon"), systemImage: "chart.line.uptrend.xyaxis")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                        Button {
                            adaptationPlanID = plan.id
                        } label: {
                            Label(tr("Adapt plan", "Tilpass plan"), systemImage: "slider.horizontal.3")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(12)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(16)
        }
        .background(ATHLTHPlanDesign.canvas)
        .accessibilityIdentifier("athlth-ipad-coach-plan-rail")
    }

}
