import Foundation
import SwiftUI

private func recoveryAIText(
    _ english: String,
    _ norwegian: String
) -> String {
    ATHLTHLocalization.choose(
        english: english,
        norwegian: norwegian
    )
}


// Coach conversation follows the selected appearance; preserve the
// original champagne styling when Midnight Navy is not selected.
private enum RecoveryCoachAccent {
    static var deep: Color {
        ATHLTHTheme.isMidnight ? ATHLTHTheme.accentDeep : Color(red: 0.59, green: 0.39, blue: 0.20)
    }
    static var light: Color {
        ATHLTHTheme.isMidnight ? ATHLTHTheme.accent : Color(red: 0.86, green: 0.70, blue: 0.48)
    }
}

// Compact Coach header: no hero photo and no fabricated online indicator.
private struct RecoveryCoachCompactHeader<Avatar: View, Trailing: View>: View {
    let title: String
    let subtitle: String
    let onBack: () -> Void
    private let avatar: Avatar
    private let trailing: Trailing

    init(
        title: String,
        subtitle: String,
        onBack: @escaping () -> Void,
        @ViewBuilder avatar: () -> Avatar,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.avatar = avatar()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.82), in: Circle())
                    .overlay {
                        Circle()
                            .stroke(Color.primary.opacity(0.09), lineWidth: 0.8)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(recoveryAIText("Back", "Tilbake"))

            Spacer(minLength: 2)

            avatar.frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            trailing.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(uiColor: .systemBackground).opacity(0.96))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 0.7)
        }
    }
}

func recoveryCoachMuscleName(_ value: String) -> String {
    guard ATHLTHLocalization.isNorwegian else { return value }
    switch value {
    case "Chest": return "Bryst"
    case "Back": return "Rygg"
    case "Shoulders": return "Skuldre"
    case "Arms": return "Armer"
    case "Core": return "Kjerne"
    case "Glutes": return "Setemuskler"
    case "Quads": return "Forside lår"
    case "Hamstrings": return "Bakside lår"
    case "Calves": return "Legger"
    case "Lower Back": return "Nedre rygg"
    case "Adductors": return "Innsiden av lårene"
    case "Hip Flexors": return "Hoftebøyere"
    case "Shins": return "Leggframside"
    default: return value
    }
}

private extension View {
    func recoveryCoachLegacyConversationPanelChrome()
        -> some View {
        self
            .background(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.97),
                        ATHLTHTheme
                            .cardWarm
                            .opacity(0.76)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 28,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 28,
                    style: .continuous
                )
            )
            .overlay(alignment: .top) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 28,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 28,
                    style: .continuous
                )
                .stroke(
                    Color.white.opacity(0.78),
                    lineWidth: 0.8
                )
            }
    }

    func recoveryCoachLegacyConversationComposerChrome()
        -> some View {
        self
            .background(.ultraThinMaterial)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(
                        Color.white.opacity(0.66)
                    )
                    .frame(height: 0.8)
            }
    }
}

/// UI-only ranking based on the same seven-day muscle recovery snapshot.
/// Do not rank by readiness: a fully recovered muscle may still have been
/// heavily trained. Minutes allow running and walking to count alongside strength.
enum RecoveryCoachMuscleRanking {
    static func mostTrained(_ statuses: [MuscleRecoveryStatus]) -> [RecoveryAIMuscleInput] {
        func minutes(_ item: MuscleRecoveryStatus) -> Double {
            item.strengthMinutes + item.runningMinutes + item.walkingMinutes
        }
        let ranked = statuses.filter { $0.completedSets > 0 || minutes($0) > 0 }
            .sorted { lhs, rhs in
                if minutes(lhs) != minutes(rhs) { return minutes(lhs) > minutes(rhs) }
                if lhs.completedSets != rhs.completedSets { return lhs.completedSets > rhs.completedSets }
                if lhs.lastTrainedAt != rhs.lastTrainedAt {
                    return (lhs.lastTrainedAt ?? .distantPast) > (rhs.lastTrainedAt ?? .distantPast)
                }
                return lhs.muscleGroup < rhs.muscleGroup
            }
        return ranked.prefix(3).map {
            RecoveryAIMuscleInput(name: $0.muscleGroup,
                recoveryPercent: ATHLTHMuscleRecoveryPresentation.percent($0),
                status: $0.statusTitle, completedSets: $0.completedSets)
        }
    }

    /// Other Coach entry points may only have a compact legacy context.
    static func fromContext(_ muscles: [RecoveryAIMuscleInput]) -> [RecoveryAIMuscleInput] {
        Array(muscles.filter { $0.completedSets > 0 }.sorted {
            if $0.completedSets != $1.completedSets { return $0.completedSets > $1.completedSets }
            return $0.name < $1.name
        }.prefix(3))
    }
}

struct RecoveryCoachInboxDestinationView:
    View {
    var initialQuestion: String? = nil
    var submitInitialQuestion = false

    @EnvironmentObject private var health:
        HealthKitManager
    @EnvironmentObject private var session:
        AppSessionStore
    @EnvironmentObject private var strengthWorkout:
        StrengthWorkoutStore

    @StateObject private var sorenessStore =
        RecoverySorenessStore()
    @State private var recoverySnapshot =
        RecoveryTrendSnapshot.empty
    @State private var derivedSnapshot =
        RecoveryDerivedSnapshot.empty
    @State private var insight:
        RecoveryAIInsight?
    @State private var isLoading = false

    var body: some View {
        Group {
            if !session.hasPaidAccess {
                ContentUnavailableView(
                    recoveryAIText(
                        "ATHLTH Coach requires ATHLTH+",
                        "ATHLTH Coach krever ATHLTH+"
                    ),
                    systemImage:
                        "sparkles",
                    description:
                        Text(
                            recoveryAIText(
                                "ATHLTH Coach uses your recovery context to answer training questions.",
                                "ATHLTH Coach bruker restitusjonsdataene dine til å svare på treningsspørsmål."
                            )
                        )
                )
            } else {
                RecoveryCoachView(
                    context:
                        coachContext,
                    insight:
                        insight ??
                        fallbackInsight,
                    showsDoneButton:
                        false,
                    initialQuestion:
                        initialQuestion,
                    submitInitialQuestion:
                        submitInitialQuestion,
                    insightMostTrainedMuscles:
                        derivedSnapshot.statuses.map { status in
                            RecoveryAIMuscleInput(name: status.muscleGroup,
                                recoveryPercent: Int((status.readinessScore * 100).rounded()),
                                status: status.statusTitle, completedSets: status.completedSets)
                        }
                )
            }
        }
        .task(id: session.profile.userID) {
            sorenessStore.reloadFromStorage()
            await loadCoachContext()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("athlth.dailyCheckInDidUpdate"))) { _ in
            sorenessStore.reloadFromStorage()
        }
    }

    private var coachContext:
        RecoveryAIContext {
        let now = Date()
        let sleepIsRecent = ATHLTHCoachHealthEvidence.valid(
            health.sleep.sleepEnd, now: now, maxAgeHours: 48
        )
        let hrvIsRecent = ATHLTHCoachHealthEvidence.valid(
            health.heart.hrvDate, now: now, maxAgeHours: 72
        )
        let restingIsRecent = ATHLTHCoachHealthEvidence.valid(
            health.heart.restingHeartRateDate, now: now, maxAgeHours: 72
        )
        let someSourceIsRecent = sleepIsRecent || hrvIsRecent || restingIsRecent
        var result = RecoveryAIContext(
            recoveryScore: someSourceIsRecent ? health.recovery.score : nil,
            recoveryState: someSourceIsRecent
                ? health.recovery.state.title : recoveryAIText(
                    "No recent measurements", "Ingen nyere målinger"
                ),
            recoveryDetail: someSourceIsRecent
                ? recoveryAIText(
                    "Locally calculated readiness. Individual measurements are dated and may be missing or stale.",
                    "Lokalt beregnet dagsform. Enkelte målinger er tidsstemplet og kan mangle eller være eldre."
                ) : recoveryAIText(
                    "Insufficient recent measurements for a current readiness assessment.",
                    "For få nyere målinger til å vurdere dagsformen i dag."
                ),
            sleepSeconds: sleepIsRecent && health.sleep.totalAsleep > 0
                ? health.sleep.totalAsleep : nil,
            baselineSleepSeconds: sleepIsRecent
                ? health.recovery.averageSleepDuration : nil,
            hrvMilliseconds: hrvIsRecent ? health.heart.hrvMilliseconds : nil,
            baselineHRVMilliseconds: hrvIsRecent
                ? health.recovery.baselineHRVMilliseconds : nil,
            restingHeartRate: restingIsRecent ? health.heart.restingHeartRate : nil,
            baselineRestingHeartRate: restingIsRecent
                ? health.recovery.baselineRestingHeartRate : nil,
            yesterdayTrainingMinutes:
                yesterdayTrainingMinutes,
            acuteTrainingMinutes:
                recoverySnapshot
                    .trainingLoad
                    .acuteMinutes,
            chronicWeeklyAverageMinutes:
                recoverySnapshot
                    .trainingLoad
                    .chronicWeeklyAverageMinutes,
            muscles:
                derivedSnapshot
                    .statuses
                    .sorted { $0.readinessScore < $1.readinessScore }
                    .prefix(10)
                    .map {
                        RecoveryAIMuscleInput(
                            name:
                                $0.muscleGroup,
                            recoveryPercent:
                                Int(
                                    (
                                        $0.readinessScore *
                                        100
                                    )
                                    .rounded()
                                ),
                            status:
                                $0.statusTitle,
                            completedSets:
                                $0.completedSets
                        )
                    },
            checkIn:
                RecoveryAICheckIn(
                    energy:
                        sorenessStore
                            .todayEnergy,
                    stress:
                        sorenessStore
                            .todayStress,
                    overallSoreness:
                        sorenessStore
                            .todayOverallSoreness,
                    motivation:
                        sorenessStore
                            .todayMotivation
                )
        )
        result.evidence = ATHLTHCoachHealthEvidence(
            capturedAt: ISO8601DateFormatter().string(from: now),
            sleepEndedAt: ATHLTHCoachHealthEvidence.iso(health.sleep.sleepEnd),
            hrvSampledAt: ATHLTHCoachHealthEvidence.iso(health.heart.hrvDate),
            restingPulseSampledAt:
                ATHLTHCoachHealthEvidence.iso(health.heart.restingHeartRateDate)
        )
        return result
    }

    private var yesterdayTrainingMinutes:
        Double {
        let calendar =
            Calendar.current
        guard let yesterday =
                calendar.date(
                    byAdding: .day,
                    value: -1,
                    to: Date()
                )
        else {
            return 0
        }

        return recoverySnapshot.days
            .first {
                calendar.isDate(
                    $0.date,
                    inSameDayAs:
                        yesterday
                )
            }?
            .trainingMinutes ??
            0
    }

    private var fallbackInsight:
        RecoveryAIInsight {
        RecoveryAIInsight(
            headline:
                health.recovery
                    .state.title,
            summary:
                health.recovery
                    .detail,
            factors: [
                RecoveryAIFactor(
                    title:
                        recoveryAIText(
                            "Sleep",
                            "Søvn"
                        ),
                    detail:
                        recoveryAIText(
                            "Compared with your recent baseline.",
                            "Sammenlignet med din nyere grunnlinje."
                        ),
                    impact:
                        "neutral"
                ),
                RecoveryAIFactor(
                    title: "HRV",
                    detail:
                        recoveryAIText(
                            "Compared with your recent baseline.",
                            "Sammenlignet med din nyere grunnlinje."
                        ),
                    impact:
                        "neutral"
                ),
                RecoveryAIFactor(
                    title:
                        recoveryAIText(
                            "Training load",
                            "Treningsbelastning"
                        ),
                    detail:
                        recoveryAIText(
                            "Based on your recent recorded training.",
                            "Basert på den siste registrerte treningen din."
                        ),
                    impact:
                        "neutral"
                )
            ],
            suggestion:
                RecoveryAISuggestion(
                    title:
                        recoveryAIText(
                            "Use today's signals",
                            "Bruk dagens signaler"
                        ),
                    subtitle:
                        recoveryAIText(
                            "Adjust as needed",
                            "Juster ved behov"
                        ),
                    reason:
                        health.recovery
                            .detail
                ),
            quickQuestions: [
                recoveryAIText(
                    "What should I train today?",
                    "Hva bør jeg trene i dag?"
                ),
                recoveryAIText(
                    "What matters most in my recovery data?",
                    "Hva er viktigst i restitusjonsdataene mine?"
                ),
                recoveryAIText(
                    "How should I plan tomorrow's workout?",
                    "Hvordan bør jeg planlegge morgendagens økt?"
                )
            ]
        )
    }

    @MainActor
    private func loadCoachContext()
        async {
        guard session.hasPaidAccess else {
            return
        }

        isLoading = true
        defer {
            isLoading = false
        }

        // Sync the locally authorized HealthKit data before deriving a
        // Coach snapshot. This operation does not contact the AI provider.
        await health.refreshAll()
        recoverySnapshot =
            await health
                .recoveryTrendSnapshot()

        derivedSnapshot =
            await RecoveryDerivedSnapshotBuilder
                .build(
                    history:
                        strengthWorkout
                            .workoutHistory,
                    sorenessRatings:
                        sorenessStore
                            .todayRatings,
                    activityLoad:
                        recoverySnapshot
                            .trainingLoad
                )

        // Build health context locally. Opening the chat never sends
        // it to an AI provider; only confirmed messages may do that.
        insight = nil
    }
}

struct RecoveryCoachView: View {
    @EnvironmentObject private var coachClubGroups: CommunityGroupStore
    @EnvironmentObject private var coachTournamentCalendar: ATHLTHTournamentCalendarStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session:
        AppSessionStore
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var goalStore: GoalStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var coachFavorites: LibraryFavoritesStore
    @EnvironmentObject private var health: HealthKitManager

    let context: RecoveryAIContext
    let insight: RecoveryAIInsight
    var showsDoneButton: Bool = true
    var initialQuestion: String? = nil
    var submitInitialQuestion = false
    var insightMostTrainedMuscles: [RecoveryAIMuscleInput]? = nil

    @State private var coachInsightExpanded = false
    /// True when little height is left above the keyboard. The insight row and
    /// the starter buttons then make room for the message field.
    @State private var isShortOfRoom = false

    @State private var didHandleIncomingQuestion = false
    @State private var incomingQuestionAwaitingConsent: String?
    @State private var question = ""
    @State private var messages:
        [RecoveryCoachMessage] = []
    @State private var quickQuestions:
        [String] = []
    @State private var isAsking = false
    @State private var errorMessage: String?
    @State private var didLoadConversation =
        false
    @State private var conversationOwnerID: UUID?
    @State private var proposalActionNotice: String?
    @State private var selectedCoachProposal: RecoveryCoachProposal?
    @State private var selectedChatPlan: ATHLTHCoachChatPlanDraft?
    @State private var selectedChatWorkout: ATHLTHCoachChatWorkoutDraft?
    @State private var routeRequest: CoachChatRouteRequest?
    private struct CoachChatRouteRequest: Identifiable {
        let id = UUID()
        let owner: UUID
        let brief: ATHLTHCoachRouteBrief
    }
    @State private var selectedLocalPlanReview: ATHLTHCoachLocalPlanReview?
    @State private var showingCoachWorkoutBuilder = false
    @State private var showingCoachPlanBuilder = false
    @State private var activeQuickWizard: ATHLTHCoachQuickAction?
    @State private var pendingWizardPrompt: String?
    @State private var pendingWizardScope: ATHLTHCoachProgressScope?
    @State private var progressScopeForNextQuestion: ATHLTHCoachProgressScope?
    @State private var showingCoachPlanAdaptation = false
    @State private var showingCoachTrainingMemory = false
    @State private var trainingMemoryDraft = ""
    @State private var structuredMemoryDraft: ATHLTHCoachPreferences?
    @State private var formMemoryEnabledDraft = true
    @State private var conversationMemoryEnabledDraft = true
    @State private var trainingMemoryOwner: UUID?
    @State private var showingCoachWorkoutProfileReview = false
    @State private var pendingWorkoutCreationPrompt = ""
    @State private var showingCoachAddConfirmation = false
    @State private var saveCoachPlanAsTemplate = false
    @State private var shareHealthForNextQuestion = false
    @State private var pendingHealthQuestion: String?
    @State private var showingHealthShareConfirmation = false
    @State private var aiConsentApproved = false
    @State private var healthConsentApproved = false
    @State private var draftHealthPermission = false
    @State private var draftAutomaticHealthPermission = false
    @State private var showingCoachConsentSheet = false
    @State private var pendingShareAfterConsent = false

    private let service = RecoveryAIService()
    private let planAdaptationService = CoachPlanAdaptationService()
    private let bottomAnchorID =
        "athlth-recovery-coach-bottom"

    var body: some View {
        ZStack {
            ATHLTHPremiumCanvas(
                accent:
                    ATHLTHTheme
                        .vitality
                        .opacity(0.10)
            )

            VStack(spacing: 0) {
                coachConversationHero
                    .zIndex(2)

                // Keep Today's Insight anchored above the conversation while
                // chat history scrolls independently beneath it.
                if coachInsightExpanded || !isShortOfRoom {
                    coachPinnedInsight
                        .zIndex(2)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(
                            alignment: .leading,
                            spacing: 14
                        ) {
                            if let proposalActionNotice {
                                Label(proposalActionNotice, systemImage: "checkmark.circle")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                    .padding(11)
                                    .background(.white.opacity(0.95),
                                                in: RoundedRectangle(cornerRadius: 13))
                            }

                            if messages.isEmpty {
                                Text(
                                    recoveryAIText(
                                        "Ask a question to start a conversation. ATHLTH Coach remembers what you talk about on this device.",
                                        "Still et spørsmål for å starte en samtale. ATHLTH Coach husker det dere snakker om på denne enheten."
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                                .padding(
                                    .horizontal,
                                    4
                                )
                            } else {
                                ForEach(messages) {
                                    message in

                                    coachMessageBubble(
                                        message
                                    )
                                }
                            }

                            if isAsking {
                                HStack(
                                    spacing: 8
                                ) {
                                    ProgressView()
                                        .controlSize(
                                            .small
                                        )

                                    Text(
                                        recoveryAIText(
                                            "ATHLTH is thinking…",
                                            "ATHLTH tenker…"
                                        )
                                    )
                                    .font(.caption)
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .mutedText
                                    )
                                }
                                .padding(
                                    .horizontal,
                                    12
                                )
                                .padding(
                                    .vertical,
                                    10
                                )
                                .background(
                                    Color.white
                                        .opacity(0.72),
                                    in:
                                        RoundedRectangle(
                                            cornerRadius: 16,
                                            style: .continuous
                                        )
                                )
                            }

                            if let errorMessage {
                                Text(
                                    errorMessage
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    .red
                                )
                                .padding(
                                    .horizontal,
                                    4
                                )
                            }

                            Color.clear
                                .frame(
                                    height: 1
                                )
                                .id(
                                    bottomAnchorID
                                )
                        }
                        .padding()
                        // Use the inspector's proposed width on the very
                        // first render, not the full iPad scene width.
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollDismissesKeyboard(
                        .interactively
                    )
                    .onChange(
                        of: messages.count
                    ) { _, _ in
                        withAnimation(
                            .easeOut(
                                duration:
                                    0.20
                            )
                        ) {
                            proxy.scrollTo(
                                bottomAnchorID,
                                anchor: .bottom
                            )
                        }
                    }
                    .onChange(
                        of: isAsking
                    ) { _, asking in
                        guard asking else {
                            return
                        }

                        withAnimation(
                            .easeOut(
                                duration:
                                    0.20
                            )
                        ) {
                            proxy.scrollTo(
                                bottomAnchorID,
                                anchor: .bottom
                            )
                        }
                    }
                    .task {
                        loadConversationIfNeeded()
                        // Allow the inspector to adopt its real width and
                        // load messages before choosing the initial offset.
                        await Task.yield()
                        proxy.scrollTo(
                            bottomAnchorID,
                            anchor: .bottom
                        )
                    }
                }
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
                .recoveryCoachLegacyConversationPanelChrome()
                .padding(
                    .horizontal,
                    4
                )
                .padding(.top, 0)
                .zIndex(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(
            edge: .bottom
        ) {
            coachComposer
        }
        .modifier(ATHLTHConversationRoomReader(isShortOfRoom: $isShortOfRoom))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(
            .inline
        )
        .toolbar(
            .hidden,
            for: .navigationBar
        )
        .toolbar(
            .hidden,
            for: .tabBar
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { gesture in
                    // NavigationBar is hidden for the Coach header. Restore
                    // the familiar iOS edge-back gesture without hijacking
                    // vertical chat scrolling or horizontal controls.
                    guard gesture.startLocation.x <= 32,
                          gesture.translation.width > 85,
                          abs(gesture.translation.height) <
                              gesture.translation.width * 0.65
                    else { return }
                    dismiss()
                }
        )
        .onAppear {
            loadConversationIfNeeded()
            loadCoachConsent()
            receiveIncomingQuestionIfNeeded()
        }
        .task(id: session.profile.userID) {
            guard session.signedIn else { return }
            let owner = session.profile.userID
            async let calendar: Bool = coachTournamentCalendar.refresh(for: owner)
            async let club: Void = coachClubGroups.refreshCalendarContent()
            _ = await (calendar, club)
        }
        .onChange(of: session.profile.userID) { _, _ in
            coachInsightExpanded = false
            messages = []
            quickQuestions = []
            question = ""
            errorMessage = nil
            didLoadConversation = false
            conversationOwnerID = nil
            trainingMemoryDraft = ""
            structuredMemoryDraft = nil
            trainingMemoryOwner = nil
            showingCoachTrainingMemory = false
            aiConsentApproved = false
            healthConsentApproved = false
            shareHealthForNextQuestion = false
            pendingHealthQuestion = nil
            pendingWizardPrompt = nil
            pendingWizardScope = nil
            progressScopeForNextQuestion = nil
            selectedCoachProposal = nil
            selectedChatPlan = nil
            selectedChatWorkout = nil
            routeRequest = nil
            selectedLocalPlanReview = nil
            loadConversationIfNeeded()
            loadCoachConsent()
        }
        .sheet(item: $selectedLocalPlanReview.keepingPresentedItemWhenInactive(scenePhase)) { review in
            ATHLTHCoachLocalPlanReviewView(review: review, ownerID: session.profile.userID) { notice in
                guard session.signedIn, conversationOwnerID == session.profile.userID else { return }
                messages.append(RecoveryCoachMessage(role: .assistant, text: notice))
                persistConversation()
                selectedLocalPlanReview = nil
            }
        }
        .sheet(item: $routeRequest.keepingPresentedItemWhenInactive(scenePhase)) { request in
            if session.signedIn, session.profile.userID == request.owner {
                ATHLTHCoachRouteGeneratorView(initialBrief: request.brief)
            }
        }
        .sheet(item: $selectedChatWorkout.keepingPresentedItemWhenInactive(scenePhase)) { draft in
            ATHLTHCoachChatWorkoutPreview(draft: draft, ownerID: session.profile.userID) {
                guard session.signedIn, conversationOwnerID == session.profile.userID else { return }
                for index in messages.indices {
                    if let item = messages[index].workoutDrafts?.firstIndex(where: { $0.id == draft.id }) {
                        messages[index].workoutDrafts?[item].used = true
                    }
                }
                persistConversation()
                selectedChatWorkout = nil
            }
        }
        .sheet(item: $selectedChatPlan.keepingPresentedItemWhenInactive(scenePhase)) { draft in
            ATHLTHCoachChatPlanPreview(draft: draft, ownerID: session.profile.userID) {
                proposalActionNotice = recoveryAIText("Plan added to your training calendar.", "Planen er lagt til i treningskalenderen.")
                if let index = messages.firstIndex(where: { $0.chatPlanDraft?.id == draft.id }) {
                    messages[index].chatPlanDraft?.used = true
                    persistConversation()
                }
                selectedChatPlan = nil
            }
        }
        .sheet(isPresented: $showingCoachWorkoutBuilder.keepingPresentedWhenInactive(scenePhase)) {
            if let proposal = selectedCoachProposal,
               let prepared = ATHLTHCoachProposalBridge.workout(proposal) {
                WorkoutTemplateBuilderView(
                    initialTitle: prepared.title,
                    initialBlocks: prepared.resolvedWorkoutBlocks,
                    initialDurationOverrideMinutes: prepared.durationMinutes,
                    draftContext: "coach-workout-\(proposal.title)",
                    onAddStandalone: { reviewed in
                        var scheduled = reviewed
                        scheduled.scheduledStart = Date()
                        session.addStandalonePlannedSession(scheduled)
                        proposalActionNotice = recoveryAIText(
                            "Edited workout added to today.",
                            "Redigert økt lagt til i dag."
                        )
                        return true
                    }
                )
            }
        }
        .sheet(item: $activeQuickWizard.keepingPresentedItemWhenInactive(scenePhase), onDismiss: { if scenePhase == .active { deliverQuickWizardResult() } }) { action in
            switch action {
            case .createWorkout:
                ATHLTHCoachWorkoutWizardView { prompt in
                    pendingWizardPrompt = prompt
                    pendingWizardScope = nil
                    activeQuickWizard = nil
                }
            case .postponeWorkout:
                ATHLTHCoachPostponeWizardView { notice in
                    proposalActionNotice = notice
                    activeQuickWizard = nil
                }
            case .createPlan:
                // Deliver through the same chat intake, not a separate generator.
                Color.clear.task {
                    pendingWizardPrompt = recoveryAIText("Create a training plan for me", "Lag en treningsplan til meg")
                    pendingWizardScope = nil
                    activeQuickWizard = nil
                }
            case .reviewProgress:
                ATHLTHCoachProgressWizardView { prompt, scope in
                    pendingWizardPrompt = prompt
                    pendingWizardScope = scope
                    activeQuickWizard = nil
                }
            }
        }
        .sheet(isPresented: $showingCoachTrainingMemory.keepingPresentedWhenInactive(scenePhase)) {
            NavigationStack {
                Form {
                    Section {
                        Toggle(recoveryAIText("Remember confirmed form choices", "Husk bekreftede skjemavalg"),
                               isOn: $formMemoryEnabledDraft)
                        Toggle(recoveryAIText("Save conversations on this device", "Lagre samtaler på denne enheten"),
                               isOn: $conversationMemoryEnabledDraft)
                    } footer: {
                        Text(recoveryAIText(
                            "Turning off form memory stops reuse and new remembered choices. Exercise exclusions still apply. Turning off chat storage deletes saved chat on Save; reopening starts fresh.",
                            "Avslått skjemaminne stopper gjenbruk og nye huskede valg. Utelatte øvelser gjelder fortsatt. Avslått samtalelagring sletter lagret chat når du lagrer; neste åpning starter på nytt."))
                    }
                    Section {
                        TextEditor(text: $trainingMemoryDraft)
                            .frame(minHeight: 160)
                    } header: {
                        Text(recoveryAIText("Training preferences", "Treningspreferanser"))
                    } footer: {
                        Text(recoveryAIText(
                            "Saved locally in your training profile. You choose when to include the notes in a question. Avoid private medical details.",
                            "Lagres lokalt i treningsprofilen. Du velger selv når notatene skal brukes i et spørsmål. Unngå private medisinske opplysninger."))
                    }
                    Section {
                        Picker(recoveryAIText("Workout focus", "Øktfokus"), selection: memoryBinding(\.workoutFocus)) {
                            Text(recoveryAIText("Not set", "Ikke valgt")).tag(nil as ATHLTHCoachChatWorkoutIntake.Focus?)
                            ForEach(ATHLTHCoachChatWorkoutIntake.Focus.allCases, id: \.rawValue) { Text($0.title).tag(Optional($0)) }
                        }
                        Picker(recoveryAIText("Plan goal", "Planmål"), selection: memoryBinding(\.planGoal)) {
                            Text(recoveryAIText("Not set", "Ikke valgt")).tag(nil as ATHLTHCoachChatPlanIntake.Goal?)
                            ForEach(ATHLTHCoachChatPlanIntake.Goal.allCases, id: \.rawValue) { Text($0.title).tag(Optional($0)) }
                        }
                        Picker(recoveryAIText("Training location", "Treningssted"), selection: memoryBinding(\.place)) {
                            Text(recoveryAIText("Not set", "Ikke valgt")).tag(nil as ATHLTHCoachChatPlanIntake.Place?)
                            ForEach(ATHLTHCoachChatPlanIntake.Place.allCases, id: \.rawValue) { Text($0.title).tag(Optional($0)) }
                        }
                        Picker(recoveryAIText("Experience", "Erfaring"), selection: memoryBinding(\.experience)) {
                            Text(recoveryAIText("Not set", "Ikke valgt")).tag(nil as ATHLTHCoachChatPlanIntake.Experience?)
                            ForEach(ATHLTHCoachChatPlanIntake.Experience.allCases, id: \.rawValue) { Text($0.title).tag(Optional($0)) }
                        }
                        if let preferences = structuredMemoryDraft {
                            Text(preferences.description).font(.subheadline)
                            LabeledContent(recoveryAIText("Excluded exercises", "Utelatte øvelser"), value: "\(preferences.excludedIDs.count)")
                            Button(recoveryAIText("Clear remembered form choices", "Slett huskede skjemavalg"), role: .destructive) {
                                var profile = ATHLTHTrainingProfile()
                                profile.coachPreferences = structuredMemoryDraft
                                profile.clearCoachFormChoices()
                                structuredMemoryDraft = profile.coachPreferences
                            }
                        } else {
                            Text(recoveryAIText("No remembered form preferences.", "Ingen huskede skjemapreferanser."))
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text(recoveryAIText("Remembered form choices", "Huskede skjemavalg"))
                    } footer: {
                        Text(recoveryAIText("Only confirmed choices from ATHLTH Coach forms are retained locally. Save to confirm deletion.",
                                            "Kun bekreftede valg fra ATHLTH Coach-skjemaer lagres lokalt. Lagre for å bekrefte sletting."))
                    }
                    Section {
                        Button(recoveryAIText("Add saved notes to my question", "Legg notatene til i spørsmålet")) {
                            guard trainingMemoryOwner == session.profile.userID, session.signedIn else { return }
                            let notes = ATHLTHCoachProfileNotesPolicy.coachContext(
                                profileNotes: ATHLTHTrainingProfile.load(userID: session.profile.userID).trainingNotes,
                                selectedByAthlete: true)
                            guard !notes.isEmpty else { return }
                            question = [question, notes].filter { !$0.isEmpty }.joined(separator: "\n\n")
                            showingCoachTrainingMemory = false
                        }
                    }
                }
                .navigationTitle(recoveryAIText("ATHLTH Coach memory", "Coach-hukommelse"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(recoveryAIText("Cancel", "Avbryt")) { showingCoachTrainingMemory = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(recoveryAIText("Save", "Lagre")) {
                            guard session.signedIn, !isAsking, trainingMemoryOwner == session.profile.userID else { return }
                            let owner = session.profile.userID
                            var profile = ATHLTHTrainingProfile.load(userID: owner)
                            profile.trainingNotes = String(trainingMemoryDraft.prefix(700))
                            var edited = structuredMemoryDraft
                            let exclusions = profile.coachPreferences?.excludedIDs ?? []
                            if !exclusions.isEmpty || edited != nil {
                                var value = edited ?? ATHLTHCoachPreferences()
                                value.excludedExerciseIDs = exclusions.isEmpty ? nil : exclusions
                                edited = value
                            }
                            profile.coachPreferences = edited
                            profile.coachFormMemoryEnabled = formMemoryEnabledDraft
                            profile.coachConversationMemoryEnabled = conversationMemoryEnabledDraft
                            profile.updatedAt = Date()
                            profile.save(userID: owner)
                            if !conversationMemoryEnabledDraft {
                                RecoveryCoachConversationPersistence.delete(userID: owner)
                            }
                            showingCoachTrainingMemory = false
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingCoachPlanAdaptation.keepingPresentedWhenInactive(scenePhase)) {
            CoachPlanAdaptationView(initialNotes: question)
        }
        .sheet(isPresented: $showingCoachWorkoutProfileReview.keepingPresentedWhenInactive(scenePhase)) {
            ATHLTHCoachWorkoutRequestSheet(
                request: pendingWorkoutCreationPrompt,
                profile: ATHLTHTrainingProfile.load(
                    userID: session.profile.userID
                )
            ) { reviewedPrompt, includesInjury in
                // Adding injury details must go through the existing
                // per-question confirmation before the model sees them.
                if includesInjury { shareHealthForNextQuestion = true }
                Task { @MainActor in
                    await Task.yield()
                    requestAnswer(reviewedPrompt, reviewedWorkout: true)
                }
            }
        }
        .sheet(isPresented: $showingCoachPlanBuilder.keepingPresentedWhenInactive(scenePhase)) {
            if let proposal = selectedCoachProposal,
               let seed = ATHLTHCoachProposalBridge.planSeed(proposal) {
                AIProgramBuilderView(
                    mode: .generate,
                    seed: seed,
                    saveAsTemplateOnly: saveCoachPlanAsTemplate,
                    onProgramCreated: {
                        proposalActionNotice = saveCoachPlanAsTemplate
                            ? recoveryAIText("Plan saved in My Plans.", "Planen er lagret i Mine planer.")
                            : recoveryAIText("Plan added to your training calendar.", "Planen er lagt til i treningskalenderen.")
                        saveCoachPlanAsTemplate = false
                    }
                )
            }
        }
        .confirmationDialog(
            recoveryAIText("Add this workout", "Legg til økten"),
            isPresented: $showingCoachAddConfirmation,
            titleVisibility: .visible
        ) {
            Button(recoveryAIText("Add to today", "Legg til i dag")) {
                addCoachWorkout(dayOffset: 0)
            }
            Button(recoveryAIText("Add to tomorrow", "Legg til i morgen")) {
                addCoachWorkout(dayOffset: 1)
            }
            Button(recoveryAIText("Edit before adding", "Rediger før du legger til")) {
                showingCoachWorkoutBuilder = true
            }
            Button(recoveryAIText("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(recoveryAIText(
                "This adds a separate planned session. It does not overwrite your active plan or save a copy to My Workouts.",
                "Dette legger til en separat planlagt økt. Aktiv plan endres ikke, og økten lagres ikke automatisk i Mine økter."
            ))
        }
        .sheet(
            isPresented: $showingCoachConsentSheet,
            onDismiss: {
                guard aiConsentApproved,
                      let pending = incomingQuestionAwaitingConsent
                else { return }
                incomingQuestionAwaitingConsent = nil
                requestAnswer(pending)
            }
        ) {
            coachConsentSheet
        }
        .alert(
            recoveryAIText(
                "Share health data with AI?",
                "Dele helsedata med AI?"
            ),
            isPresented: $showingHealthShareConfirmation
        ) {
            Button(
                recoveryAIText("Cancel", "Avbryt"),
                role: .cancel
            ) {
                pendingHealthQuestion = nil
                shareHealthForNextQuestion = false
            }
            Button(recoveryAIText("Share and send", "Del og send")) {
                guard let pending = pendingHealthQuestion else { return }
                pendingHealthQuestion = nil
                shareHealthForNextQuestion = false
                Task {
                    await ask(pending, shareHealthData: true)
                }
            }
        } message: {
            Text(
                recoveryAIText(
                    "This approval allows local health context for this question only. Automatic plan changes are disabled in private chat.",
                    "Godkjenningen gir tilgang til lokal helseinformasjon kun for dette spørsmålet. Automatiske planendringer er deaktivert i privat chat."
                )
            )
        }
    }


    // First-use opt-in for third-party AI; health sharing is a separate,
    // default-off choice, and must still be confirmed for each message.
    private var coachConsentSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 31, weight: .medium))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(width: 65, height: 65)
                        .background(
                            ATHLTHTheme.accentSoft,
                            in: RoundedRectangle(cornerRadius: 21)
                        )

                    Text(recoveryAIText(
                        "Before you chat with ATHLTH Coach",
                        "Før du chatter med ATHLTH Coach"
                    ))
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(ATHLTHTheme.primaryText)

                    Text(recoveryAIText(
                        "Ordinary chat with ATHLTH Coach uses local Apple AI when available, with built-in ATHLTH guidance otherwise. Separate plan tools may still use an external provider.",
                        "Vanlig chat med ATHLTH Coach bruker lokal Apple AI når tilgjengelig, ellers innebygd veiledning fra ATHLTH. Separate planverktøy kan fortsatt bruke en ekstern leverandør."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 12) {
                        Label(
                            recoveryAIText(
                                "AI chat (required to use ATHLTH Coach)",
                                "AI-chat (nødvendig for å bruke ATHLTH Coach)"
                            ),
                            systemImage: "bubble.left.and.bubble.right.fill"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)

                        Text(recoveryAIText(
                            "Choose 'Allow AI chat' to use ATHLTH Coach. Ordinary chat is processed on this device. You can decline without affecting other features.",
                            "Velg «Tillat AI-chat» for å bruke ATHLTH Coach. Vanlig chat behandles på denne enheten. Du kan avslå uten at andre funksjoner påvirkes."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)

                        Divider()

                        Toggle(isOn: $draftHealthPermission) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(recoveryAIText(
                                    "Allow optional health-data sharing",
                                    "Tillat frivillig deling av helsedata"
                                ))
                                .font(.subheadline.weight(.semibold))

                                Text(recoveryAIText(
                                    "Sleep, HRV, resting heart rate, workout load, muscle recovery and check-in values. Off by default.",
                                    "Søvn, HRV, hvilepuls, treningsbelastning, muskelrestitusjon og innsjekk. Av som standard."
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(ATHLTHTheme.accentDeep)

                        Text(recoveryAIText(
                            "This does not send health metrics automatically. Health-related ATHLTH Coach actions require a separate confirmation for each question.",
                            "Dette sender ikke helsemålinger automatisk. ATHLTH Coach-funksjoner som bruker helseopplysninger krever egen bekreftelse for hvert spørsmål."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)

                        Divider()

                        Toggle(isOn: $draftAutomaticHealthPermission) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(recoveryAIText(
                                    "ATHLTH Coach · automatic health access",
                                    "ATHLTH Coach · automatisk helsetilgang"
                                ))
                                .font(.subheadline.weight(.semibold))

                                Text(recoveryAIText(
                                    "Separate ongoing health access is not enabled in this release. Existing permissions do not enable it automatically.",
                                    "Kontinuerlig helsetilgang er ikke aktivert i denne versjonen. Tidligere tillatelser aktiverer den ikke automatisk."
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(ATHLTHTheme.accentDeep)
                        .disabled(
                            !RecoveryCoachHealthSharingPreferences
                                .automaticTransferApprovedForRelease ||
                            !draftHealthPermission
                        )

                        if !RecoveryCoachHealthSharingPreferences
                            .automaticTransferApprovedForRelease {
                            Label(
                                recoveryAIText(
                                    "Not available yet. Automatic sharing remains blocked until the provider agreement, international transfers, retention and risk assessment have been verified.",
                                    "Ikke tilgjengelig ennå. Automatisk deling er sperret til databehandleravtale, overføring, lagring og risikovurdering er verifisert."
                                ),
                                systemImage: "lock.shield"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(17)
                    .background(
                        Color.white.opacity(0.94),
                        in: RoundedRectangle(cornerRadius: 21)
                    )

                    NavigationLink {
                        LegalDocumentView(kind: .privacy)
                    } label: {
                        Label(
                            recoveryAIText(
                                "Read the privacy policy",
                                "Les personvernerklæringen"
                            ),
                            systemImage: "doc.text"
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    }

                    Button {
                        saveCoachConsent()
                    } label: {
                        Text(recoveryAIText(
                            aiConsentApproved
                                ? "Save privacy choices"
                                : "Allow AI chat and continue",
                            aiConsentApproved
                                ? "Lagre personvernvalg"
                                : "Tillat AI-chat og fortsett"
                        ))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 51)
                        .background(
                            ATHLTHTheme.accentDeep,
                            in: RoundedRectangle(cornerRadius: 17)
                        )
                    }
                    .buttonStyle(.plain)

                    if aiConsentApproved {
                        Button(role: .destructive) {
                            revokeCoachConsent()
                        } label: {
                            Text(recoveryAIText(
                                "Withdraw AI permission",
                                "Trekk tilbake AI-tillatelsen"
                            ))
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                        }
                    } else {
                        Button {
                            showingCoachConsentSheet = false
                            dismiss()
                        } label: {
                            Text(recoveryAIText("Not now", "Ikke nå"))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(22)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHTheme.canvasTop)
            .navigationTitle(
                recoveryAIText("Privacy choices", "Personvernvalg")
            )
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(!aiConsentApproved)
    }

    /// Messages from the Home composer are handled only after explicit Send.
    /// Keep the question visible during the consent flow, and never send
    /// anything merely because a grey placeholder or suggestion is displayed.
    @MainActor
    private func receiveIncomingQuestionIfNeeded() {
        guard !didHandleIncomingQuestion,
              let incoming = initialQuestion?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !incoming.isEmpty
        else { return }

        didHandleIncomingQuestion = true
        question = incoming
        guard submitInitialQuestion else { return }

        if aiConsentApproved {
            requestAnswer(incoming)
        } else {
            // After consenting, the sheet's onDismiss runs the same message
            // through the existing privacy and workout-review gates.
            incomingQuestionAwaitingConsent = incoming
        }
    }

    @MainActor
    private func loadCoachConsent() {
        let saved = RecoveryCoachConsentPreferences.load(
            userID: session.profile.userID
        )
        aiConsentApproved = saved != nil
        healthConsentApproved = saved?.healthSharingAllowed ?? false
        draftHealthPermission = healthConsentApproved
        draftAutomaticHealthPermission =
            RecoveryCoachHealthSharingPreferences.canAutomaticallyShare(
                userID: session.profile.userID
            )
        if !aiConsentApproved {
            showingCoachConsentSheet = true
        }
    }

    @MainActor
    private func saveCoachConsent() {
        let saved = RecoveryCoachConsentPreferences.approve(
            userID: session.profile.userID,
            healthSharingAllowed: draftHealthPermission
        )
        aiConsentApproved = true
        healthConsentApproved = saved.healthSharingAllowed

        // Save a distinct, versioned health-sharing choice. When the
        // compliance gate is closed, requested automatic access can only
        // become per-question access, never ongoing permission.
        let requestedMode: RecoveryCoachHealthSharingMode =
            !healthConsentApproved ? .off :
            draftAutomaticHealthPermission ? .automatic :
            .confirmEveryQuestion
        RecoveryCoachHealthSharingPreferences.save(
            userID: session.profile.userID,
            requestedMode: requestedMode
        )
        draftAutomaticHealthPermission =
            RecoveryCoachHealthSharingPreferences.canAutomaticallyShare(
                userID: session.profile.userID
            )

        if !healthConsentApproved {
            shareHealthForNextQuestion = false
            pendingHealthQuestion = nil
        } else if pendingShareAfterConsent {
            // Transfer still requires confirmation when the message is sent.
            shareHealthForNextQuestion = true
        }
        pendingShareAfterConsent = false
        showingCoachConsentSheet = false
    }

    @MainActor
    private func revokeCoachConsent() {
        RecoveryCoachConsentPreferences.revoke(
            userID: session.profile.userID
        )
        aiConsentApproved = false
        healthConsentApproved = false
        draftHealthPermission = false
        draftAutomaticHealthPermission = false
        shareHealthForNextQuestion = false
        pendingHealthQuestion = nil
        pendingShareAfterConsent = false
        showingCoachConsentSheet = false
        dismiss()
    }

    private var coachPinnedInsight: some View {
        VStack(spacing: 0) {
            if coachInsightExpanded {
                if context.recoveryScore != nil || !coachVisibleMuscles.isEmpty ||
                    context.sleepSeconds != nil || context.hrvMilliseconds != nil ||
                    context.restingHeartRate != nil {
                    // Fit the short card when possible. Only use an internal
                    // scroll view for large accessibility text / tight space.
                    ViewThatFits(in: .vertical) {
                        coachInsightCard.fixedSize(horizontal: false, vertical: true)
                        ScrollView {
                            coachInsightCard
                        }
                        .scrollIndicators(.visible)
                    }
                    .frame(maxHeight: 264)
                    .accessibilityLabel(recoveryAIText(
                        "Today's detailed insight", "Detaljer for dagens innsikt"
                    ))
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        Text(recoveryAIText(
                            "No recovery measurements available. You can still ask training questions.",
                            "Ingen restitusjonsmålinger tilgjengelig. Du kan fortsatt stille spørsmål om trening."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Spacer(minLength: 0)
                        collapseInsightButton
                    }
                    .padding(12)
                }
            } else {
                Button {
                    withAnimation(.easeInOut(duration: 0.20)) {
                        coachInsightExpanded = true
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.bar.fill")
                            .font(.title3)
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(recoveryAIText("TODAY'S INSIGHT", "DAGENS INNSIKT"))
                                .font(.caption.weight(.bold))
                                .tracking(1)
                                .foregroundStyle(ATHLTHTheme.primaryText)
                            Text(context.recoveryScore.map {
                                recoveryAIText("Readiness \($0)", "Dagsform \($0)")
                            } ?? recoveryAIText("No measurements yet", "Ingen målinger ennå"))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(recoveryAIText("Expand insight", "Utvid dagens innsikt"))
            }
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 17)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.95))
    }

    private var collapseInsightButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.20)) {
                coachInsightExpanded = false
            }
        } label: {
            Image(systemName: "chevron.up")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recoveryAIText("Collapse insight", "Skjul dagens innsikt"))
    }

    // Symbol-only vector traced from the supplied ATHLTH brand artwork.
    // Keep the original proportions; the small badge does not include the wordmark.
    private var coachBrandMark: some View {
        let contours: [[(CGFloat, CGFloat)]] = [
            [
                (254, 3), (247, 0), (235, 1), (230, 4), (222, 14), (222, 16), (198, 63),
                (196, 65), (196, 67), (194, 69), (165, 128), (163, 130), (148, 161), (146, 163),
                (146, 165), (144, 167), (98, 257), (88, 266), (78, 270), (14, 270), (10, 271),
                (3, 276), (0, 283), (0, 290), (5, 299), (13, 303), (105, 303), (117, 300),
                (125, 295), (133, 287), (138, 276), (140, 274), (146, 260), (148, 258), (167, 219),
                (169, 217), (200, 155), (202, 153), (202, 151), (204, 149), (223, 110), (230, 103),
                (234, 101), (244, 101), (248, 103), (254, 109), (309, 237), (319, 246), (329, 249),
                (367, 249), (368, 248), (335, 176), (327, 156), (322, 147), (322, 145), (317, 136),
                (313, 125), (308, 116), (304, 105), (289, 74), (286, 65), (279, 52), (262, 12)
            ],
            [
                (211, 218), (212, 230), (224, 256), (228, 268), (260, 342), (272, 373), (276, 380),
                (282, 386), (288, 389), (300, 390), (311, 385), (320, 375), (359, 319), (368, 310),
                (377, 305), (383, 303), (469, 303), (475, 301), (482, 293), (483, 284), (481, 278),
                (478, 274), (469, 270), (358, 270), (346, 273), (337, 278), (326, 289), (308, 315),
                (302, 321), (299, 318), (292, 298), (289, 293), (278, 264), (253, 206), (249, 202),
                (242, 198), (229, 197), (221, 201), (215, 207)
            ]
        ]
        let scale: CGFloat = 25 / 483
        return Path { path in
            for contour in contours {
                guard let first = contour.first else { continue }
                path.move(to: CGPoint(x: first.0 * scale, y: first.1 * scale))
                for point in contour.dropFirst() {
                    path.addLine(to: CGPoint(x: point.0 * scale, y: point.1 * scale))
                }
                path.closeSubpath()
            }
        }
        .fill(Color.white)
        .frame(width: 25, height: 390 * scale)
    }

    private var coachConversationHero:
        some View {
        RecoveryCoachCompactHeader(
            title:
                "ATHLTH Coach",
            subtitle:
                recoveryAIText(
                    "Your personal ATHLTH Coach",
                    "Din personlige treningscoach"
                ),
            onBack: {
                dismiss()
            }
        ) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(
                                    red: 0.09,
                                    green: 0.12,
                                    blue: 0.18
                                ),
                                ATHLTHTheme
                                    .accentDeep
                            ],
                            startPoint:
                                .topLeading,
                            endPoint:
                                .bottomTrailing
                        )
                    )

                coachBrandMark
                    .accessibilityHidden(true)
            }
            .overlay {
                Circle()
                    .stroke(
                        Color.white
                            .opacity(0.86),
                        lineWidth: 1.4
                    )
            }
        } trailing: {
            Menu {
                Button {
                    requestAnswer(recoveryAIText("Review my active plan", "Gjennomgå treningsplanen min"))
                } label: {
                    Label(
                        recoveryAIText("Review active plan", "Gjennomgå aktiv plan"),
                        systemImage: "calendar.badge.clock"
                    )
                }
                .disabled(session.activePlan == nil)

                Button {
                    guard session.signedIn else { return }
                    trainingMemoryOwner = session.profile.userID
                    let profile = ATHLTHTrainingProfile.load(userID: session.profile.userID)
                    trainingMemoryDraft = profile.trainingNotes
                    structuredMemoryDraft = profile.coachPreferences
                    formMemoryEnabledDraft = profile.remembersCoachForms
                    conversationMemoryEnabledDraft = profile.remembersCoachConversations
                    showingCoachTrainingMemory = true
                } label: {
                    Label(recoveryAIText("ATHLTH Coach memory", "Coach-hukommelse"), systemImage: "person.text.rectangle")
                }

                Button {
                    question = recoveryAIText(
                        "Review my last seven days of training using the available recorded data. Summarize consistency, progress, recovery and what to prioritize next week. Distinguish missing data from actual results.",
                        "Evaluer de siste syv dagene med trening ut fra tilgjengelige registrerte data. Oppsummer kontinuitet, fremgang, restitusjon og hva jeg bør prioritere neste uke. Skill manglende data fra faktiske resultater."
                    )
                } label: {
                    Label(recoveryAIText("Weekly review", "Ukesevaluering"), systemImage: "calendar")
                }

                Button(
                    role: .destructive
                ) {
                    messages
                        .removeAll()
                    quickQuestions =
                        contextAwareQuestions()
                    errorMessage = nil
                    RecoveryCoachConversationPersistence.delete(
                        userID: session.profile.userID
                    )
                } label: {
                    Label(
                        recoveryAIText(
                            "Start new conversation",
                            "Start ny samtale"
                        ),
                        systemImage:
                            "bubble.left.and.exclamationmark.bubble.right"
                    )
                }
            } label: {
                Image(
                    systemName:
                        "ellipsis"
                )
                .font(
                    .system(
                        size: 17,
                        weight: .bold
                    )
                )
                .foregroundStyle(ATHLTHTheme.primaryText)
                .frame(width: 42, height: 42)
                .background(Color.white.opacity(0.85), in: Circle())
                .overlay {
                    Circle()
                        .stroke(Color.primary.opacity(0.09), lineWidth: 0.8)
                }
            }
        }
    }

    @MainActor
    private func addCoachWorkout(dayOffset: Int) {
        guard let proposal = selectedCoachProposal,
              var workout = ATHLTHCoachProposalBridge.validatedWorkout(proposal,
                  library: exerciseLibrary.selectableExercises) else {
            proposalActionNotice = recoveryAIText(
                "Review the proposal in the editor before adding.",
                "Gjennomgå forslaget i øktbyggeren før du legger det til."
            )
            return
        }
        let date = Calendar.current.date(byAdding: .day, value: dayOffset, to: Date())
            ?? Date()
        workout.scheduledStart = dayOffset == 0 ? Date() :
            (Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: date) ?? date)
        session.addStandalonePlannedSession(workout)
        proposalActionNotice = recoveryAIText(
            "Added to your upcoming workouts.", "Lagt til blant dine kommende økter."
        )
    }

    private var coachInsightCard:
        some View {
        ATHLTHUnifiedCard {
            HStack(
                alignment: .center,
                spacing: 14
            ) {
                scoreBadge

                VStack(
                    alignment: .leading,
                    spacing: 3
                ) {
                    Text(
                        context
                            .recoveryState
                    )
                    .font(
                        .headline
                    )

                    Text(
                        context.recoveryDetail.isEmpty ? insight.summary
                            : context.recoveryDetail
                    )
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )
                    .lineLimit(2)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
                }

                Spacer(minLength: 0)
                collapseInsightButton
            }
            .padding(.top, 2)

            HStack(spacing: 7) {
                coachMetricTile(
                    title:
                        recoveryAIText(
                            "Sleep",
                            "Søvn"
                        ),
                    value:
                        sleepValue,
                    icon:
                        "moon.fill",
                    tint:
                        .indigo
                )

                coachMetricTile(
                    title: "HRV",
                    value:
                        hrvValue,
                    icon:
                        "heart.fill",
                    tint:
                        .red
                )

                coachMetricTile(
                    title:
                        recoveryAIText(
                            "RHR",
                            "Hvilepuls"
                        ),
                    value:
                        restingHeartRateValue,
                    icon:
                        "heart.fill",
                    tint:
                        .pink
                )

                coachMetricTile(
                    title:
                        recoveryAIText(
                            "Load",
                            "Belastning"
                        ),
                    value:
                        loadValue,
                    icon:
                        "chart.bar.fill",
                    tint:
                        .green
                )
            }
            .padding(.top, 8)

            coachMuscleReadinessSection
                .padding(.top, 8)
        }
    }

    private var coachVisibleMuscles: [RecoveryAIMuscleInput] {
        insightMostTrainedMuscles ?? context.muscles
    }

    private var coachMuscleReadinessSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "figure.strengthtraining.traditional")
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                Text(recoveryAIText("MUSCLE RECOVERY · LAST 14 DAYS", "MUSKELRESTITUSJON · SISTE 14 DAGER"))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                Spacer(minLength: 0)
            }

            if coachVisibleMuscles.isEmpty {
                Text(recoveryAIText(
                    "Not enough recorded muscle data in the last 14 days.",
                    "For lite registrerte muskeldata de siste 14 dagene."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                let ready = coachVisibleMuscles.filter { $0.recoveryPercent >= MuscleRecoveryStatus.readyPercent }
                    .sorted { $0.recoveryPercent > $1.recoveryPercent }
                let rest = coachVisibleMuscles.filter { $0.recoveryPercent < MuscleRecoveryStatus.readyPercent }
                    .sorted { $0.recoveryPercent < $1.recoveryPercent }
                coachRecoveryRows(recoveryAIText("READY TO TRAIN", "KLAR FOR TRENING"), muscles: Array(ready.prefix(2)))
                coachRecoveryRows(recoveryAIText("NEEDS RECOVERY", "TRENGER RESTITUSJON"), muscles: Array(rest.prefix(2)))
            }

            Text(recoveryAIText(
                "Estimated recovery based on logged training, not a medical assessment.",
                "Estimert restitusjon basert på registrert trening, ikke en medisinsk vurdering."
            ))
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 3)
    }

    @ViewBuilder
    private func coachRecoveryRows(_ title: String, muscles: [RecoveryAIMuscleInput]) -> some View {
        if !muscles.isEmpty {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ATHLTHInsightsStyle.muted)
            ForEach(muscles, id: \.name) { muscle in
                HStack(spacing: 7) {
                    Circle().fill(ATHLTHMuscleRecoveryPresentation.tint(muscle.recoveryPercent))
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(recoveryCoachMuscleName(muscle.name)).font(.caption)
                    Spacer(minLength: 4)
                    Text("\(muscle.recoveryPercent)%")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(ATHLTHMuscleRecoveryPresentation.tint(muscle.recoveryPercent))
                }
            }
        }
    }

    private var scoreBadge:
        some View {
        ZStack {
            Circle()
                .stroke(
                    Color.primary
                        .opacity(0.07),
                    lineWidth: 6
                )

            Circle()
                .trim(
                    from: 0,
                    to:
                        Double(
                            context
                                .recoveryScore ??
                            0
                        ) / 100
                )
                .stroke(
                    scoreTint,
                    style:
                        StrokeStyle(
                            lineWidth: 6,
                            lineCap: .round
                        )
                )
                .rotationEffect(
                    .degrees(-90)
                )

            Text(
                context
                    .recoveryScore
                    .map(String.init) ??
                "—"
            )
            .font(
                .system(
                    size: 19,
                    weight: .bold,
                    design: .rounded
                )
            )
        }
        .frame(
            width: 58,
            height: 58
        )
    }

    private func coachMetricTile(
        title: String,
        value: String,
        icon: String,
        tint: Color
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 4
        ) {
            HStack(spacing: 4) {
                Image(
                    systemName: icon
                )
                .font(
                    .system(
                        size: 9,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    tint
                )

                Text(title)
                    .font(
                        .system(
                            size: 10,
                            weight: .medium
                        )
                    ).minimumScaleFactor(0.8)
                    .foregroundStyle(
                        .secondary
                    )
                    .lineLimit(1)
            }

            Text(value)
                .font(
                    .system(
                        size: 12.5,
                        weight: .bold
                    )
                )
                .lineLimit(1)
                .minimumScaleFactor(
                    0.70
                )
        }
        .padding(
            .horizontal,
            8
        )
        .padding(
            .vertical,
            8
        )
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .background(
            tint.opacity(0.055),
            in:
                RoundedRectangle(
                    cornerRadius: 12,
                    style: .continuous
                )
        )
    }

    private var coachComposer:
        some View {
        VStack(spacing: 8) {
            // Contextual next steps belong to the latest answer, not the keyboard.
            // Keep the full starter grid for a new conversation when it fits.
            if messages.isEmpty && !isShortOfRoom {
            ATHLTHCoachStarterActions(
                onSelect: { action in
                    if action == .createPlan {
                        requestAnswer(recoveryAIText("Create a training plan for me", "Lag en treningsplan til meg"))
                    } else if action == .createWorkout {
                        requestAnswer(recoveryAIText("Plan a workout for me today", "Planlegg en treningsøkt for meg i dag"))
                    } else { activeQuickWizard = action }
                },
                isDisabled: isAsking
            )
            } else {
                Menu {
                    ForEach(ATHLTHCoachQuickAction.allCases) { action in
                        Button {
                            if action == .createPlan {
                                requestAnswer(recoveryAIText("Create a training plan for me", "Lag en treningsplan til meg"))
                            } else if action == .createWorkout {
                                requestAnswer(recoveryAIText("Plan a workout for me today", "Planlegg en treningsøkt for meg i dag"))
                            } else { activeQuickWizard = action }
                        } label: { Label(action.title, systemImage: action.symbol) }
                    }
                } label: {
                    Label(recoveryAIText("Quick actions", "Snarveier"), systemImage: "plus.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minHeight: 44)
                }
                .disabled(isAsking)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
            }

            HStack(spacing: 9) {
                TextField(
                    recoveryAIText(
                        "Ask ATHLTH Coach…",
                        "Spør ATHLTH Coach…"
                    ),
                    text: $question,
                    axis: .vertical
                )
                .lineLimit(1...4)
                .submitLabel(.send)
                .onSubmit {
                    requestAnswer(question)
                }
                .padding(
                    .horizontal,
                    15
                )
                .padding(
                    .vertical,
                    11
                )
                .background(
                    Color.white
                        .opacity(0.93),
                    in:
                        RoundedRectangle(
                            cornerRadius: 20,
                            style: .continuous
                        )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 20,
                        style: .continuous
                    )
                    .stroke(
                        Color.white
                            .opacity(0.92),
                        lineWidth: 0.8
                    )
                }
                .shadow(
                    color:
                        ATHLTHTheme
                            .accentDeep
                            .opacity(0.035),
                    radius: 8,
                    y: 3
                )

                Button {
                    requestAnswer(question)
                } label: {
                    Image(
                        systemName:
                            "arrow.up"
                    )
                    .font(
                        .system(
                            size: 15,
                            weight: .bold
                        )
                    )
                    .foregroundStyle(
                        .white
                    )
                    .frame(
                        width: 44,
                        height: 44
                    )
                    .background(
                        RecoveryCoachAccent.light,
                        in: Circle()
                    )
                }
                .buttonStyle(.plain)
                .disabled(
                    question
                        .trimmingCharacters(
                            in:
                                .whitespacesAndNewlines
                        )
                        .isEmpty ||
                    isAsking
                )
                .opacity(
                    question
                        .trimmingCharacters(
                            in:
                                .whitespacesAndNewlines
                        )
                        .isEmpty
                        ? 0.45
                        : 1
                )
            }
            .padding(
                .horizontal,
                14
            )
        }
        .padding(
            .vertical,
            9
        )
        .recoveryCoachLegacyConversationComposerChrome()
    }

    @ViewBuilder
    private func coachMessageBubble(
        _ message: RecoveryCoachMessage
    ) -> some View {
        if message.planIntake?.submitted == true || message.workoutIntake?.submitted == true {
            Text(recoveryAIText("Form submitted", "Skjema sendt"))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 36)
        } else {
        HStack(alignment: .bottom) {
            if message.role == .user {
                Spacer(
                    minLength: 54
                )
            }

            if message.role == .assistant {
                Image(
                    systemName: "sparkles"
                )
                .font(
                    .system(
                        size: 12,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    .white
                )
                .frame(
                    width: 28,
                    height: 28
                )
                .background(
                    Color(
                        red: 0.11,
                        green: 0.14,
                        blue: 0.20
                    ),
                    in: Circle()
                )
            }

            VStack(
                alignment:
                    message.role == .user
                        ? .trailing
                        : .leading,
                spacing: 4
            ) {
                Text(message.text)
                    .font(.subheadline)
                    .foregroundStyle(
                        message.role == .user
                            ? Color.white
                            : ATHLTHTheme
                                .primaryText
                    )
                    .lineSpacing(3)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
                    .padding(
                        .horizontal,
                        15
                    )
                    .padding(
                        .vertical,
                        11
                    )
                    .background(
                        message.role == .user
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [
                                        RecoveryCoachAccent.deep,
                                        RecoveryCoachAccent.light
                                    ],
                                    startPoint:
                                        .topLeading,
                                    endPoint:
                                        .bottomTrailing
                                )
                            )
                            : AnyShapeStyle(
                                Color.white
                                    .opacity(0.96)
                            ),
                        in:
                            RoundedRectangle(
                                cornerRadius: 20,
                                style:
                                    .continuous
                            )
                    )
                    .overlay {
                        if message.role != .user {
                            RoundedRectangle(
                                cornerRadius: 20,
                                style: .continuous
                            )
                            .stroke(
                                Color.white
                                    .opacity(0.92),
                                lineWidth: 0.8
                            )
                        }
                    }
                    .shadow(
                        color:
                            message.role == .user
                                ? RecoveryCoachAccent.deep
                                    .opacity(0.10)
                                : ATHLTHTheme
                                    .accentDeep
                                    .opacity(0.04),
                        radius: 8,
                        y: 3
                    )

                if let planID = message.planReviewPlanID,
                   message.role == .assistant,
                   messages.last(where: { $0.planReviewPlanID != nil })?.id == message.id {
                    coachInlinePlanReview(
                        planID: planID,
                        version: message.planReviewPlanVersion
                    )
                }

                if let intake = message.planIntake, message.role == .assistant, intake.submitted {
                    Text(recoveryAIText("Form submitted", "Skjema sendt"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                } else if let intake = message.planIntake, message.role == .assistant {
                    ATHLTHCoachChatPlanIntakeCard(
                        intake: intake,
                        onChange: { updated in
                            guard conversationOwnerID == session.profile.userID, session.signedIn,
                                  let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
                            messages[index].planIntake = updated
                            persistConversation()
                        },
                        onGenerate: { confirmed in
                            generateChatPlan(confirmed, messageID: message.id)
                        }
                    )
                }
                if let review = message.localPlanReview, message.role == .assistant {
                    Button {
                        selectedLocalPlanReview = review
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "calendar.badge.clock").foregroundStyle(ATHLTHTrainDesign.bronze)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(recoveryAIText("PLAN REVIEW", "PLANGJENNOMGANG")).font(.caption2).foregroundStyle(.secondary)
                                Text(review.title).font(.headline)
                                Text(recoveryAIText("Open findings and proposals", "Åpne funn og forslag")).font(.caption)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.padding(14).background(.white, in: RoundedRectangle(cornerRadius: 18))
                    }.buttonStyle(.plain)
                }
                if let intake = message.workoutIntake, message.role == .assistant {
                    ATHLTHCoachChatWorkoutIntakeCard(intake: intake, onChange: { updated in
                        guard session.signedIn, conversationOwnerID == session.profile.userID,
                              let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
                        messages[index].workoutIntake = updated
                        persistConversation()
                    }, onGenerate: { confirmed in
                        Task { await generateChatWorkout(confirmed, messageID: message.id) }
                    }, onGenerateWithCloud: { confirmed in
                        Task { await generateChatWorkout(confirmed, messageID: message.id, preferCloud: true) }
                    }, onFindRoute: { confirmed in
                        guard session.signedIn, conversationOwnerID == session.profile.userID,
                              messages.last?.id == message.id else { return }
                        openCoachRoute(distance: confirmed.cardioSetup?.distanceKilometers, walking: confirmed.focus == .walking,
                            easy: confirmed.enduranceGoal == "easy")
                    })
                    .disabled(isAsking || intake.submitted)
                }
                if let drafts = message.workoutDrafts, message.role == .assistant {
                    ForEach(drafts) { draft in
                        Button { selectedChatWorkout = draft } label: {
                            ATHLTHCoachChatWorkoutCard(draft: draft)
                        }.buttonStyle(.plain)
                    }
                }
                if let draft = message.chatPlanDraft, message.role == .assistant {
                    Button {
                        selectedChatPlan = draft
                    } label: {
                        ATHLTHCoachChatPlanCard(draft: draft)
                    }
                    .buttonStyle(.plain)
                }
                if let proposal = message.proposal, message.role == .assistant {
                    ATHLTHCoachProposalCard(
                        proposal: proposal,
                        onAdd: {
                            selectedCoachProposal = proposal
                            proposalActionNotice = nil
                            if proposal.isWorkout {
                                showingCoachAddConfirmation = true
                            } else {
                                saveCoachPlanAsTemplate = false
                                showingCoachPlanBuilder = true
                            }
                        },
                        onSave: {
                            selectedCoachProposal = proposal
                            proposalActionNotice = nil
                            if proposal.isWorkout {
                                if let workout = ATHLTHCoachProposalBridge.validatedWorkout(proposal,
                                    library: exerciseLibrary.selectableExercises) {
                                    _ = session.saveSharedWorkout(workout)
                                    proposalActionNotice = recoveryAIText(
                                        "Saved in My Workouts.", "Lagret i Mine økter."
                                    )
                                } else {
                                    proposalActionNotice = recoveryAIText(
                                        "Review the workout before saving.",
                                        "Gjennomgå økten før lagring."
                                    )
                                }
                            } else {
                                saveCoachPlanAsTemplate = true
                                showingCoachPlanBuilder = true
                            }
                        }
                    )
                }

                if let ids = message.evidenceIDs, !ids.isEmpty, message.role == .assistant {
                    ATHLTHCoachEvidenceDisclosure(ids: ids, version: message.evidencePolicyVersion)
                }

                if message.role == .assistant, messages.last?.id == message.id,
                   !isAsking, !contextualActions(for: message).isEmpty {
                    ATHLTHCoachFollowUpChips(actions: contextualActions(for: message),
                        onSelect: { action in performFollowUp(action, answerID: message.id) },
                        disabled: !session.signedIn || conversationOwnerID != session.profile.userID)
                }

                Text(
                    message.createdAt
                        .formatted(
                            date: .omitted,
                            time: .shortened
                        )
                )
                .font(.caption2)
                .foregroundStyle(
                    .tertiary
                )
            }

            if message.role == .assistant {
                // Structured plan forms need more width than ordinary bubbles.
                // Retain the original breathing room for plain chat messages.
                Spacer(minLength: message.planIntake != nil || message.chatPlanDraft != nil ? 8 : 54)
            }
        }
        .frame(
            maxWidth: .infinity
        )
        }
    }

    private func contextualActions(for answer: RecoveryCoachMessage) -> [ATHLTHCoachFollowUpAction] {
        guard let index = messages.firstIndex(where: { $0.id == answer.id }) else { return [] }
        let history = messages.prefix(index)
        let source = history.last(where: { $0.role == .user })?.text ?? ""
        // An answer built on personal data is not read again by the model, so
        // the coach must not offer to explain it further.
        return ATHLTHCoachFollowUpAction.suggestions(for: answer, question: source,
            previousIntake: history.last?.workoutIntake)
            .filter { answer.isGeneralAnswer == true || ($0 != .explain && $0 != .otherIdeas) }
    }

    @MainActor
    private func performFollowUp(_ action: ATHLTHCoachFollowUpAction, answerID: UUID) {
        guard !isAsking, session.signedIn, conversationOwnerID == session.profile.userID,
              let answer = messages.last, answer.id == answerID,
              contextualActions(for: answer).contains(action) else { return }
        let source = messages.dropLast().last(where: { $0.role == .user })?.text ?? ""
        switch action {
        case .assessDistance:
            shareHealthForNextQuestion = true
            requestAnswer(source)
        case .findRoute:
            openCoachRoute(distance: ATHLTHCoachRunningIntelligence.proposedDistance(source), walking: false)
        case .question(let question):
            requestAnswer(question)
        case .explain:
            requestAnswer(recoveryAIText("Explain your last answer in more detail.", "Forklar det siste svaret ditt litt nærmere."))
        case .otherIdeas:
            requestAnswer(recoveryAIText("Give me two other relevant suggestions for what we just discussed.", "Gi meg to andre relevante forslag til det vi nettopp snakket om."))
        case .build, .alternatives, .adjust, .recommended:
            guard aiConsentApproved,
                  RecoveryCoachConsentPreferences.load(userID: session.profile.userID) != nil else {
                requestAnswer(recoveryAIText("Plan a workout for me", "Planlegg en økt for meg"))
                return
            }
            // Clone only the intake that belongs to the displayed workout drafts.
            // For ordinary advice derive a fresh editable intake from the user's words.
            let previous = answer.workoutDrafts?.isEmpty == false
                ? messages.dropLast().last?.workoutIntake : nil
            var intake = previous ?? ATHLTHCoachChatWorkoutIntake.prefilled(from: source,
                preferences: ATHLTHTrainingProfile.load(userID: session.profile.userID).activeCoachPreferences)
            intake.prepareCardioSetup(from: source)
            if let setting = intake.cardioSetup?.setting {
                intake.place = setting == .outdoor ? .outdoors : .gym
            }
            intake.submitted = false
            intake.rememberPreferences = nil
            intake.date = max(intake.date, Calendar.current.startOfDay(for: Date()))
            if action == .alternatives && intake.treadmillMinutes == nil {
                intake.alternatives = 2
            } else if action != .adjust { intake.alternatives = 1 }
            var recommendationReason: String?
            if action == .recommended && intake.focus == .running {
                let allowed = CoachHistoryPermission.isEnabled(userID: session.profile.userID) &&
                    intake.forTogether != true && Calendar.current.isDateInToday(intake.date)
                let setting = intake.cardioSetup?.setting
                let advice = ATHLTHCoachRunningIntelligence.distanceRecommendation(
                    kilometers: intake.cardioSetup?.distanceKilometers,
                    workouts: allowed ? health.workouts : [],
                    context: allowed ? context : nil,
                    indoor: setting.map { $0 != .outdoor },
                    plannedToday: allowed ? coachPlannedCountToday() : 0,
                    requestedMinutes: intake.minutes,
                    norwegian: ATHLTHLocalization.isNorwegian)
                // A recommendation is explicitly a new option. The user's
                // original requested distance remains available via Build.
                if advice.rest {
                    appendRestRecommendation(action)
                    return
                }
                if advice.walking {
                    intake.focus = .walking
                    intake.cardioSetup?.distanceKilometers = nil
                    if setting == .inclinedTreadmill {
                        intake.cardioSetup?.setting = .treadmill
                        intake.cardioSetup?.inclinePercent = nil
                    }
                } else if !advice.keepDistance {
                    intake.cardioSetup?.distanceKilometers = nil
                }
                // Preserve the shared policy's chosen intensity, except for
                // incline requests (whose workload is not comparable).
                let protect = allowed && coachProtectsUpcoming(on: intake.date)
                intake.enduranceGoal = advice.walking || protect || intake.cardioSetup?.setting == .inclinedTreadmill
                    ? "easy" : advice.purpose.rawValue
                if advice.purpose == .intervals && !advice.walking &&
                    intake.cardioSetup?.setting != .inclinedTreadmill {
                    intake.cardioSetup?.warmup = true
                    intake.cardioSetup?.cooldown = true
                }
                intake.minutes = max(intake.durationRange.lowerBound, advice.minutes)
                intake.alternatives = 1
                recommendationReason = protect && !advice.walking
                    ? recoveryAIText("Keep this session easy to leave room for the upcoming training or event.",
                        "Hold denne økten lett for å ha overskudd til kommende trening eller arrangement.")
                    : advice.reason
            } else if action == .recommended {
                let allowed = CoachHistoryPermission.isEnabled(userID: session.profile.userID) &&
                    intake.forTogether != true && Calendar.current.isDateInToday(intake.date)
                let now = Date()
                let personal = allowed ? context : nil
                let workouts = allowed ? health.workouts : []
                let completed = WorkoutSummary.completedHistory(workouts,
                    from: now.addingTimeInterval(-28 * 86400), through: now, minimumDuration: 5 * 60)
                let readiness = ATHLTHUniversalCoachPolicy.dailyReadiness(context: personal, now: now)
                let otherToday = completed.contains { Calendar.current.isDateInToday($0.startDate) } ||
                    (allowed && coachPlannedCountToday() > 0)
                let history = allowed ? ATHLTHCoachStrengthComparableHistory.independentCompletedWorkouts(
                    strengthWorkout.workoutHistory, now: now, earliest: now.addingTimeInterval(-28 * 86400))
                    .filter(ATHLTHCoachStrengthComparableHistory.hasWorkingSetExposure) : []
                let walks = completed.filter { $0.activity == .walking || $0.activity == .hiking }
                let relevant = intake.isStrengthFocus ? history.count : walks.count
                let latest = intake.isStrengthFocus ? history.first.flatMap { $0.endedAt } : walks.map(\.endDate).max()
                let gap = latest.map { Int(now.timeIntervalSince($0) / 86400) }
                let review = ATHLTHCoachStrengthComparableHistory.latestReview(history: history, now: now)
                let affectedMuscles = personal?.muscles.filter {
                    (0..<MuscleRecoveryStatus.readyPercent).contains($0.recoveryPercent)
                } ?? []
                let focus = intake.focus
                let groups = intake.activeMuscleGroups
                let localFatigue: Bool
                if intake.isStrengthFocus {
                    localFatigue = exerciseLibrary.selectableExercises.contains { entry in
                        let selected = !groups.isEmpty ? groups.contains { $0.matches(entry) } :
                            focus == .fullBody || entry.exercise.primaryMuscles.contains { muscle in
                                let normalized = ATHLTHExerciseReferenceResolver.key(muscle)
                                return focus == .arms ? ["biceps","triceps","forearms"].contains(normalized) :
                                    normalized.contains(ATHLTHExerciseReferenceResolver.key(focus.muscle ?? focus.rawValue))
                            }
                        return selected && ATHLTHCoachChatWorkoutFactory.recoveryPenalty(
                            primary: entry.exercise.snapshot.primaryMuscles,
                            secondary: entry.exercise.snapshot.secondaryMuscles ?? [], muscles: affectedMuscles) > 0
                    }
                } else {
                    localFatigue = affectedMuscles.contains { muscle in
                        ["leg","bein","ben","lår","quadr","hamstring","calf","legg","glut","sete","hofte","hip"].contains { key in
                            muscle.name.lowercased().contains(key)
                        }
                    }
                }
                let level = ATHLTHUniversalCoachPolicy.dailyTrainingLevel(readiness: readiness,
                    sessions28: relevant, daysSinceRelevantSession: gap,
                    recentRelevantLoad: gap.map { $0 < 2 } == true && localFatigue,
                    recoveryWarning: localFatigue || ATHLTHUniversalCoachPolicy.dailyLoadWarning(personal),
                    otherTrainingToday: otherToday,
                    supportsProgression: intake.isStrengthFocus
                        ? review.map { $0.comparedExercises > 0 && $0.needsReview == 0 } == true : true,
                    protectsUpcoming: allowed && coachProtectsUpcoming(on: intake.date))
                if level == .recovery {
                    appendRestRecommendation(action)
                    return
                }
                intake.recommendedDailyLevel = level
                intake.alternatives = 1
                if intake.isStrengthFocus {
                    if level == .easy {
                        intake.method = .traditional
                        intake.minutes = max(intake.durationRange.lowerBound, min(intake.minutes, 30))
                    }
                    recommendationReason = level == .progression ? recoveryAIText(
                        "Your recent comparable strength sessions support considering progression within familiar loads. I will only suggest an additional repetition where the existing progression rules support it.",
                        "Sammenlignbare styrkeøkter gir grunnlag for å vurdere progresjon med kjent belastning. Jeg foreslår bare en ekstra repetisjon der de eksisterende progresjonsreglene støtter det.") :
                        level == .normal ? recoveryAIText("Your established training supports a normal strength session. A short break does not erase that foundation.",
                        "Treningsgrunnlaget ditt støtter en normal styrkeøkt. En kort pause nullstiller ikke kapasiteten.") :
                        recoveryAIText("I suggest a lighter strength session without automatic progression based on available recovery and training evidence.",
                        "Jeg foreslår en lettere styrkeøkt uten automatisk progresjon, ut fra tilgjengelig restitusjon og treningsgrunnlag.")
                } else if intake.focus == .walking {
                    intake.enduranceGoal = level == .progression ? "intervals" : level == .normal ? "steady" : "easy"
                    if intake.cardioSetup?.setting == .inclinedTreadmill { intake.enduranceGoal = "easy" }
                    recommendationReason = level == .easy ? recoveryAIText("An easy walk fits the available information best.", "En rolig gåtur passer best med informasjonen vi har.") :
                        recoveryAIText("Your walking history supports a controlled brisker session, within familiar duration.", "Gåhistorikken din gir grunnlag for en kontrollert, friskere økt innenfor vant varighet.")
                } else {
                    if level == .easy { intake.recoveryGoal = "calm"; intake.minutes = min(intake.minutes, 15) }
                    recommendationReason = recoveryAIText("Recovery is optional and should not become another demanding workout.", "Restitusjonstrening er valgfritt og skal ikke bli en ny krevende økt.")
                }
            }
            if intake.cardioSetup?.distanceKilometers != nil {
                if action != .recommended { intake.enduranceGoal = "easy" }
                intake.alternatives = 1
            }
            messages.append(RecoveryCoachMessage(role: .user, text: action.title))
            var reply = recoveryAIText("Review the workout details. I’ll create a proposal from your choices; nothing is added until you confirm.",
                "Se over øktvalgene. Jeg lager forslag ut fra det du velger – ingenting legges til før du bekrefter.")
            if action == .alternatives {
                reply = recoveryAIText("Compare two workout proposals based on these choices. Review the setup before I build them.",
                    "Sammenlign to øktforslag ut fra disse valgene. Se over oppsettet før jeg bygger dem.")
            }
            if let recommendationReason {
                reply = recommendationReason + " " + recoveryAIText("Confirm the workout setting below.", "Bekreft treningsstedet under.")
                if intake.enduranceGoal == "intervals" {
                    reply += " " + recoveryAIText("The recommended intervals are time-based; your original distance remains available through Build workout.",
                        "De anbefalte dragene er tidsbaserte. Den opprinnelige distansen kan fortsatt velges via Bygg økt.")
                }
            } else if previous == nil && !source.isEmpty {
                // Preserve the original user requirement visibly, even if the
                // deterministic prefill cannot represent every constraint.
                reply += "\n\n" + recoveryAIText("Your request: ", "Utgangspunkt: ") + String(source.prefix(280))
            }
            if intake.cardioSetup?.distanceKilometers != nil && recommendationReason == nil {
                reply = recoveryAIText("Confirm the setting and preparation for your run.", "Bekreft treningssted og oppvarming for løpeturen.")
            }
            messages.append(RecoveryCoachMessage(role: .assistant, text: reply, workoutIntake: intake))
            errorMessage = nil
            persistConversation()
        }
    }

    private func appendRestRecommendation(_ action: ATHLTHCoachFollowUpAction) {
        messages.append(RecoveryCoachMessage(role: .user, text: action.title))
        messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
            "Today's recovery indicators suggest prioritizing rest. Gentle activity is optional if you feel well; there is no need to make up training.",
            "Dagens restitusjonsindikatorer tilsier at du bør prioritere hvile. Lett aktivitet er valgfritt hvis du føler deg i form; du trenger ikke ta igjen trening.")))
        persistConversation()
    }

    private func coachSchedule() -> ATHLTHCoachTrainingContext.Snapshot {
        let owner = session.profile.userID
        let now = Date()
        let responses = coachClubGroups.calendarEventRSVPs.filter { $0.userID == owner && $0.status == "going" }
        let accepted = Set(responses.map(\.eventID))
        var commitments: [ATHLTHCoachTrainingContext.Commitment] = []
        if session.signedIn {
            commitments = coachClubGroups.calendarEvents.compactMap { event in
                guard accepted.contains(event.id), ["upcoming", "live"].contains(event.status),
                      (event.endsAt ?? event.startsAt) >= now else { return nil }
                let duration = event.endsAt.map { max(1, Int($0.timeIntervalSince(event.startsAt) / 60)) }
                return .init(id: event.id, title: ATHLTHLocalization.choose(english: "Club workout", norwegian: "Klubbøkt"), activity: event.activityType,
                             start: event.startsAt, durationMinutes: duration)
            }
            if coachTournamentCalendar.accountID == owner {
                commitments += coachTournamentCalendar.items.filter { $0.deadlineAt >= now }.map {
                    .init(id: $0.id, title: ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse"), activity: "competition",
                          start: max($0.opensAt, now), durationMinutes: nil)
                }
            }
        }
        return ATHLTHCoachTrainingContext.snapshot(activePlan: session.activePlan, goals: goalStore.activeGoals,
            standalone: session.standalonePlannedSessions, commitments: commitments)
    }

    private func coachProtectsUpcoming(on date: Date) -> Bool {
        ATHLTHUniversalCoachPolicy.protectsUpcomingTraining(coachSchedule(),
            eventDeadlines: goalStore.activeGoals.filter { $0.category == .event }.compactMap(\.deadline),
            on: date)
    }

    private func coachPlannedCountToday() -> Int {
        let iso = ISO8601DateFormatter()
        return coachSchedule().upcoming.filter { item in
            iso.date(from: item.date).map { Calendar.current.isDateInToday($0) } == true
        }.count
    }

    private func openCoachRoute(distance: Double?, walking: Bool, easy: Bool = true) {
        guard session.signedIn, conversationOwnerID == session.profile.userID else { return }
        var brief = ATHLTHCoachRouteBrief()
        brief.selectActivity(walking ? .walking : .running)
        brief.startMode = .nearby
        brief.preferLessClimbing = easy
        if let distance, (0.8...30).contains(distance) {
            brief.useDistance = true
            brief.distanceKilometers = distance
            brief.maximumDistanceKilometers = nil
        }
        routeRequest = CoachChatRouteRequest(owner: session.profile.userID, brief: brief)
    }

    private func memoryBinding<T>(_ keyPath: WritableKeyPath<ATHLTHCoachPreferences, T?>) -> Binding<T?> {
        Binding(get: { structuredMemoryDraft?[keyPath: keyPath] }, set: { value in
            var preferences = structuredMemoryDraft ?? ATHLTHCoachPreferences()
            preferences[keyPath: keyPath] = value
            structuredMemoryDraft = preferences
        })
    }

    @MainActor
    private func loadConversationIfNeeded() {
        guard !didLoadConversation else {
            return
        }
        guard session.signedIn else { return }
        didLoadConversation = true
        conversationOwnerID = session.profile.userID
        guard ATHLTHTrainingProfile.load(userID: session.profile.userID).remembersCoachConversations else {
            RecoveryCoachConversationPersistence.delete(userID: session.profile.userID)
            messages = []
            quickQuestions = contextAwareQuestions()
            return
        }

        let currentSignature =
            try? RecoveryAIService
                .cacheSignature(
                    for: context
                )

        if let saved =
                RecoveryCoachConversationPersistence
                    .load(
                        userID:
                            session
                                .profile
                                .userID
                    ) {
            messages =
                saved.messages

            if saved.contextSignature ==
                currentSignature,
               !saved.quickQuestions.isEmpty {
                quickQuestions =
                    normalizedQuestions(
                        saved
                            .quickQuestions
                    )
            } else {
                quickQuestions =
                    contextAwareQuestions()
                persistConversation(
                    contextSignature:
                        currentSignature
                )
            }
        } else {
            quickQuestions =
                contextAwareQuestions()
            persistConversation(
                contextSignature:
                    currentSignature
            )
        }
    }

    @MainActor
    private func deliverQuickWizardResult() {
        guard let pendingWizardPrompt else { return }
        self.pendingWizardPrompt = nil
        progressScopeForNextQuestion = pendingWizardScope
        pendingWizardScope = nil
        if progressScopeForNextQuestion != nil {
            shareHealthForNextQuestion = true
        }
        question = pendingWizardPrompt
        requestAnswer(pendingWizardPrompt)
    }

    @MainActor
    private func requestAnswer(
        _ rawQuestion: String, reviewedWorkout: Bool = false
    ) {
        let clean = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isAsking else { return }

        guard aiConsentApproved,
              RecoveryCoachConsentPreferences.load(
                userID: session.profile.userID
              ) != nil
        else {
            incomingQuestionAwaitingConsent = clean
            pendingShareAfterConsent = shareHealthForNextQuestion
            draftHealthPermission = false
            showingCoachConsentSheet = true
            return
        }

        // A greeting needs no health data and no question about sharing it.
        if ATHLTHCoachSmallTalk.isSmallTalk(clean) {
            Task { await ask(clean, shareHealthData: false) }
            return
        }

        if shareHealthForNextQuestion && !healthConsentApproved {
            incomingQuestionAwaitingConsent = clean
            pendingShareAfterConsent = true
            draftHealthPermission = false
            draftAutomaticHealthPermission = false
            showingCoachConsentSheet = true
            return
        }

        if RecoveryCoachHealthSharingPreferences.canAutomaticallyShare(
            userID: session.profile.userID
        ) {
            // Still blocked by the release-level compliance gate. Should
            // this ever be enabled, the user must have explicitly opted in
            // through the separate v2 privacy choice.
            Task {
                await ask(clean, shareHealthData: true)
            }
        } else if shareHealthForNextQuestion {
            pendingHealthQuestion = clean
            showingHealthShareConfirmation = true
        } else {
            Task {
                await ask(clean, shareHealthData: false)
            }
        }
    }

    @MainActor
    private func ask(
        _ rawQuestion: String,
        shareHealthData: Bool
    ) async {
        let clean =
            rawQuestion
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )

        guard !clean.isEmpty,
              !isAsking,
              aiConsentApproved,
              let currentConsent = RecoveryCoachConsentPreferences.load(
                  userID: session.profile.userID
              ),
              !shareHealthData || (
                  currentConsent.healthSharingAllowed &&
                  RecoveryCoachHealthSharingPreferences.effectiveMode(
                      userID: session.profile.userID
                  ) != .off
              )
        else {
            return
        }

        let requestOwnerID = session.profile.userID
        guard conversationOwnerID == requestOwnerID, session.signedIn else { return }
        let selectedScope = progressScopeForNextQuestion
        // Do not include unrelated past messages in a scoped review.
        let priorHistory = selectedScope == nil ? messages : []
        messages.append(
            RecoveryCoachMessage(
                role: .user,
                text: clean
            )
        )

        question = ""
        isAsking = true
        errorMessage = nil
        persistConversation()
        defer {
            isAsking = false
            progressScopeForNextQuestion = nil
            if selectedScope != nil {
                shareHealthForNextQuestion = false
            }
        }

        do {
            if let smallTalk = ATHLTHCoachSmallTalk.reply(
                to: clean, appIsNorwegian: ATHLTHLocalization.isNorwegian) {
                messages.append(RecoveryCoachMessage(role: .assistant, text: smallTalk.text,
                    followUpQuestions: smallTalk.questions))
                persistConversation()
                return
            }
            if ATHLTHCoachLocalGoalReview.isRequest(clean) {
                guard shareHealthData else {
                    messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
                        "Enable health/training for this question to review your personal goals.",
                        "Aktiver Helse/trening for dette spørsmålet for å gjennomgå dine personlige mål.")))
                    persistConversation()
                    return
                }
                let profile = ATHLTHTrainingProfile.load(userID: requestOwnerID)
                let report = ATHLTHCoachLocalGoalReview.render(goals: goalStore.activeGoals, profile: profile,
                    norwegian: ATHLTHLocalization.isNorwegian)
                messages.append(RecoveryCoachMessage(role: .assistant, text: report))
                persistConversation()
                return
            }
            if ATHLTHCoachLocalPlanReview.isMoveRequest(clean) {
                messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
                    "Choose the exact workout and a new date. Nothing moves before confirmation.",
                    "Velg hvilken økt og hvilken ny dato. Ingenting flyttes før du bekrefter.")))
                persistConversation()
                activeQuickWizard = .postponeWorkout
                return
            }
            if ATHLTHCoachLocalPlanReview.isReviewRequest(clean) {
                appendPrivatePlanReview()
                persistConversation()
                return
            }
            if ATHLTHCoachReadQuery.isRequest(clean) {
                guard shareHealthData else {
                    messages.append(RecoveryCoachMessage(role: .assistant,
                        text: recoveryAIText("Enable health/training for this question to search your recorded workouts. No history was accessed.",
                            "Aktiver Helse/trening for dette spørsmålet for å søke i registrerte økter. Ingen historikk er hentet.")))
                    persistConversation()
                    return
                }
                let readQuery = try await ATHLTHCoachReadRouter.query(clean)
                guard session.signedIn, session.profile.userID == requestOwnerID,
                      conversationOwnerID == requestOwnerID,
                      RecoveryCoachConsentPreferences.load(userID: requestOwnerID)?.healthSharingAllowed == true,
                      RecoveryCoachHealthSharingPreferences.effectiveMode(userID: requestOwnerID) != .off else { return }
                if let readQuery {
                    let records = try await coachReadRecords()
                    guard session.signedIn, session.profile.userID == requestOwnerID,
                          conversationOwnerID == requestOwnerID,
                          RecoveryCoachConsentPreferences.load(userID: requestOwnerID)?.healthSharingAllowed == true,
                          RecoveryCoachHealthSharingPreferences.effectiveMode(userID: requestOwnerID) != .off else { return }
                    messages.append(RecoveryCoachMessage(role: .assistant, text: ATHLTHCoachReadExecutor.render(
                        readQuery, records: records, norwegian: ATHLTHLocalization.isNorwegian)))
                } else {
                    messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
                        "That filter is not supported yet. Try a weekly report or runs over 5 km with average heart rate below 150.",
                        "Dette filteret støttes ikke ennå. Prøv en ukesrapport eller løpeøkter over 5 km med snittpuls under 150.")))
                }
                persistConversation()
                return
            }
            if selectedScope == nil, let distance = ATHLTHCoachRunningIntelligence.proposedDistance(clean),
               !ATHLTHCoachChatWorkoutIntake.isRequest(clean), !ATHLTHCoachRouteIntent.isRequest(clean) {
                if shareHealthData {
                    let q = clean.lowercased()
                    let indoor: Bool? = ["mølle", "innendørs", "treadmill", "indoor"].contains(where: { q.contains($0) }) ? true :
                        (["utendørs", " ute", "outdoors", "outside"].contains(where: { q.contains($0) }) ? false : nil)
                    let runs = health.workouts.filter { $0.activity == .running }.map(ATHLTHCoachRunningIntelligence.Exposure.init)
                    let scheduled = coachPlannedCountToday()
                    let review = ATHLTHCoachRunningIntelligence.distanceAssessment(kilometers: distance,
                        history: runs, context: context, indoor: indoor, plannedToday: scheduled,
                        workouts: health.workouts, norwegian: ATHLTHCoachMessageLanguage.responseCode(for: clean) != "en")
                    messages.append(RecoveryCoachMessage(role: .assistant, text: review,
                        evidenceIDs: ["running-exposure-2025", "who-activity"],
                        evidencePolicyVersion: ATHLTHUniversalCoachPolicy.evidenceVersion, personalDistanceAssessment: true))
                } else {
                    let norwegian = ATHLTHCoachMessageLanguage.responseCode(for: clean) != "en"
                    let reviewed = ATHLTHUniversalCoachPolicy.educationAnswer(clean, norwegian: norwegian)
                    let answer = reviewed?.answer ?? recoveryAIText("The distance may be suitable depending on your recent running and current capacity.", "Distansen kan passe, avhengig av nylig løping og kapasitet.")
                    messages.append(RecoveryCoachMessage(role: .assistant,
                        text: answer + "\n\n" + recoveryAIText("Choose Use my training data for a local assessment of your recent running, muscle estimates and available recovery information.",
                            "Velg Vurder med mine data for en lokal vurdering av løpshistorikk, muskelestimater og tilgjengelig restitusjonsinformasjon."),
                        evidenceIDs: ["running-exposure-2025", "who-activity"],
                        evidencePolicyVersion: ATHLTHUniversalCoachPolicy.evidenceVersion))
                }
                persistConversation()
                return
            }
            let priorPlanQuestion = priorHistory.last(where: { $0.role == .user })?.text
            let continuingPlanQuestion = priorHistory.last?.role == .assistant &&
                priorHistory.last?.planIntake == nil && priorHistory.last?.chatPlanDraft == nil &&
                priorPlanQuestion.map(ATHLTHCoachChatPlanIntake.isCreationRequest) == true
            if ATHLTHCoachChatPlanIntake.isCreationRequest(clean) || continuingPlanQuestion {
                let request = continuingPlanQuestion ? (priorPlanQuestion ?? "") + "\n" + clean : clean
                let baseline = ATHLTHCoachChatPlanIntake.prefilled(from: request,
                    preferences: ATHLTHTrainingProfile.load(userID: requestOwnerID).activeCoachPreferences)
                let patch = selectedScope == nil ? try await ATHLTHIntelligenceEngine.localPlanIntent(request) : nil
                guard !Task.isCancelled, session.signedIn, session.profile.userID == requestOwnerID,
                      conversationOwnerID == requestOwnerID, aiConsentApproved,
                      RecoveryCoachConsentPreferences.load(userID: requestOwnerID) != nil else { return }
                let resolution = patch?.resolve(baseline: baseline)
                var reply = recoveryAIText(
                    "I'll prepare a real plan for you. Confirm or adjust these details first.",
                    "Jeg lager et konkret planutkast til deg. Bekreft eller juster opplysningene først.")
                if resolution?.needsReview == true {
                    reply += "\n\n" + recoveryAIText("Some requirements need manual adjustment in the plan editor. Review before using the plan.",
                        "Noen krav må tilpasses manuelt i planbyggeren. Se gjennom planen før du tar den i bruk.")
                }
                messages.append(RecoveryCoachMessage(role: .assistant, text: reply,
                    planIntake: resolution?.intake ?? baseline))
                persistConversation()
                return
            }
            let recentWorkout = priorHistory.suffix(4).reversed().compactMap(\.workoutIntake).first
            let latestDrafts = priorHistory.last?.workoutDrafts
            let singleRecentDraft = latestDrafts?.count == 1 && latestDrafts?.first?.used == false ? latestDrafts?.first : nil
            let explicitWorkout = ATHLTHCoachChatWorkoutIntake.isRequest(clean) ||
                ATHLTHCoachChatWorkoutIntake.explicitHybridSplit(clean) != nil
            let planAdjustment = ATHLTHCoachPlanChatIntent.isAdjustmentRequest(clean, hasActivePlan: session.activePlan != nil)
            // Explicit plan actions and scoped health queries stay on their
            // dedicated routes; AI only proposes an editable workout intake.
            if selectedScope == nil && !planAdjustment {
                let baseline = ATHLTHCoachChatWorkoutIntake.prefilled(from: clean,
                    preferences: ATHLTHTrainingProfile.load(userID: requestOwnerID).activeCoachPreferences)
                let offlineRevision = singleRecentDraft != nil && recentWorkout != nil
                    ? ATHLTHCoachWorkoutIntentPatch.explicitExerciseRevision(clean) : nil
                let patch: ATHLTHCoachWorkoutIntentPatch?
                if let offlineRevision { patch = offlineRevision }
                else { patch = try await ATHLTHIntelligenceEngine.localWorkoutIntent(clean, previous: recentWorkout) }
                guard !Task.isCancelled, session.signedIn, session.profile.userID == requestOwnerID,
                      conversationOwnerID == requestOwnerID, aiConsentApproved,
                      RecoveryCoachConsentPreferences.load(userID: requestOwnerID) != nil else { return }
                let resolved = patch?.resolve(source: clean, baseline: baseline, previous: recentWorkout)
                let distanceRevision = recentWorkout.flatMap { ATHLTHCoachChatWorkoutIntake.cardioDistanceFollowUp(clean, previous: $0) }
                let fallback = recentWorkout.flatMap { ATHLTHCoachChatWorkoutIntake.durationFollowUp(clean, previous: $0) }
                if var intake = distanceRevision ?? resolved?.intake ?? fallback ?? (explicitWorkout ? baseline : nil) {
                    var keptOthers = false
                    if patch?.action == "revise", let old = patch?.excludeExercises, old.count == 1,
                       patch?.includeExercises?.count == 1, let singleRecentDraft,
                       let revised = ATHLTHCoachWorkoutIntentPatch.retainingOtherExercises(intake, from: singleRecentDraft.workout, replacing: old[0]) {
                        intake = revised
                        keptOthers = true
                    }
                    var reply = intake.forTogether == true
                        ? recoveryAIText("Confirm a shared workout that suits everyone. Choose participants in the workout editor.",
                            "Bekreft en fellesøkt som passer alle. Velg deltakere i øktbyggeren.")
                        : recoveryAIText("Review the interpreted workout details. I'll build a real workout using the available library.",
                            "Se gjennom øktønsket jeg har tolket. Jeg bygger en konkret økt med tilgjengelige bibliotekøvelser.")
                    if patch?.action == "revise" || fallback != nil || distanceRevision != nil {
                        reply = recoveryAIText("I've updated the workout choices. Review them before generating a new proposal.",
                            "Jeg har oppdatert øktvalgene. Se over dem før jeg lager et nytt forslag.")
                    }
                    if keptOthers {
                        reply += "\n\n" + recoveryAIText("I'll keep the other exercises and recalculate the training prescription. Review the new proposal before use.",
                            "Jeg beholder de øvrige øvelsene og beregner treningsinnholdet på nytt. Se gjennom det nye forslaget før bruk.")
                    }
                    if resolved?.needsReview == true {
                        reply += "\n\n" + recoveryAIText("Some requested details cannot be represented automatically. Check the choices and add any missing constraints in the workout editor before training.",
                            "Noen av ønskene kan ikke legges inn automatisk. Kontroller valgene og legg inn eventuelle manglende krav i øktbyggeren før du trener.")
                    }
                    intake.prepareCardioSetup(from: clean)
                    if let setting = intake.cardioSetup?.setting { intake.place = setting == .outdoor ? .outdoors : .gym }
                    if intake.cardioSetup?.distanceKilometers != nil { intake.enduranceGoal = "easy"; intake.alternatives = 1 }
                    messages.append(RecoveryCoachMessage(role: .assistant, text: reply, workoutIntake: intake))
                    persistConversation()
                    return
                }
            } else if explicitWorkout && !planAdjustment {
                var intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: clean,
                    preferences: ATHLTHTrainingProfile.load(userID: requestOwnerID).activeCoachPreferences)
                intake.prepareCardioSetup(from: clean)
                if let setting = intake.cardioSetup?.setting { intake.place = setting == .outdoor ? .outdoors : .gym }
                if intake.cardioSetup?.distanceKilometers != nil { intake.enduranceGoal = "easy"; intake.alternatives = 1 }
                messages.append(RecoveryCoachMessage(role: .assistant,
                    text: recoveryAIText("Review the workout choices before generating.", "Se gjennom øktvalgene før jeg lager et forslag."),
                    workoutIntake: intake))
                persistConversation()
                return
            }
            // An explicit command to change an existing plan uses the real
            // plan-diff generator, not an ungrounded chat suggestion.
            if ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
                clean, hasActivePlan: session.activePlan != nil
            ) {
                await respondToPlanChangeRequest(clean, sharingApproved: shareHealthData)
                guard session.signedIn, session.profile.userID == requestOwnerID else { return }
                persistConversation()
                return
            }

            let reply =
                try await service.ask(
                    clean,
                    context: shareHealthData &&
                        (selectedScope?.contains(.recovery) ?? true)
                        ? context : .withoutHealthData,
                    history: priorHistory,
                    shareHealthData: shareHealthData,
                    shareHealthAutomatically:
                        RecoveryCoachHealthSharingPreferences.canAutomaticallyShare(
                            userID: session.profile.userID
                        ),
                    coachStrengthContext: shareHealthData &&
                        (selectedScope?.contains(.strength) ?? true)
                        ? ATHLTHCoachStrengthIntelligence.snapshot(
                            from: strengthWorkout.workoutHistory,
                            windowDays: selectedScope?.windowDays ?? 56
                          )
                        : nil,
                    coachRunningContext: shareHealthData &&
                        (selectedScope?.contains(.running) ?? true)
                        ? ATHLTHCoachRunningIntelligence.snapshot(
                            from: ATHLTHRunningPerformanceHistory.load(
                                userID: session.profile.userID
                            ),
                            windowDays: selectedScope?.windowDays ?? 56
                          )
                        : nil,
                    coachTrainingContext: shareHealthData &&
                        (selectedScope == nil ||
                         selectedScope?.contains(.goals) == true ||
                         selectedScope?.contains(.plan) == true)
                        ? ATHLTHCoachTrainingContext.snapshot(
                            activePlan: selectedScope == nil ||
                                selectedScope?.contains(.plan) == true
                                ? session.activePlan : nil,
                            goals: selectedScope == nil ||
                                selectedScope?.contains(.goals) == true
                                ? goalStore.activeGoals : []
                          )
                        : nil,
                    coachWeekReview: shareHealthData && selectedScope == nil
                        ? ATHLTHTrainingWeekReview.calculate(ATHLTHRecordedWorkoutProjection().recordings(
                            session: session, health: health, strength: strengthWorkout, phone: phoneWorkout))
                        : nil
                )

            guard !Task.isCancelled, session.signedIn, session.profile.userID == requestOwnerID,
                  conversationOwnerID == requestOwnerID, aiConsentApproved,
                  let latestConsent = RecoveryCoachConsentPreferences.load(userID: requestOwnerID),
                  !shareHealthData || (latestConsent.healthSharingAllowed &&
                    RecoveryCoachHealthSharingPreferences.effectiveMode(userID: requestOwnerID) != .off) else { return }
            messages.append(
                RecoveryCoachMessage(
                    role: .assistant,
                    text: reply.answer,
                    proposal: reply.proposal,
                    followUpQuestions: normalizedQuestions(reply.quickQuestions),
                    evidenceIDs: reply.evidenceIDs,
                    evidencePolicyVersion: reply.evidenceIDs == nil ? nil : ATHLTHUniversalCoachPolicy.evidenceVersion,
                    isGeneralAnswer: reply.isGeneralAnswer
                )
            )

            let nextQuestions =
                normalizedQuestions(
                    reply
                        .quickQuestions
                )

            quickQuestions =
                nextQuestions.isEmpty
                    ? contextAwareQuestions()
                    : nextQuestions

            persistConversation()
        } catch {
            guard session.signedIn, session.profile.userID == requestOwnerID else { return }
            errorMessage =
                error.localizedDescription
            quickQuestions =
                contextAwareQuestions()
            persistConversation()
        }
    }

    @MainActor
    private func coachReadRecords() async throws -> [ATHLTHCoachReadRecord] {
        let owner = session.profile.userID
        let linked = strengthWorkout.workoutHistory.filter { $0.isFinished }
        let summaries = health.hasRequestedAuthorization ? try await health.workoutHistory() : []
        try Task.checkCancellation()
        guard session.signedIn, session.profile.userID == owner else { throw CancellationError() }
        let importedIDs = Set(summaries.map(\.id))
        // A local completed session is still evidence if its linked HealthKit
        // record is not returned. Avoid repeatedly scanning the local history.
        let local = linked.filter { item in
            item.healthMetrics.healthKitWorkoutUUID.map { !importedIDs.contains($0) } ?? true
        }.map(SocialPublishableWorkout.init)
        let linkedByHealthID = Dictionary(linked.compactMap { item in
            item.healthMetrics.healthKitWorkoutUUID.map { ($0, item) }
        }, uniquingKeysWith: { first, _ in first })
        let imported = summaries.map { summary -> SocialPublishableWorkout in
            if let item = linkedByHealthID[summary.id] {
                return SocialPublishableWorkout(strengthWorkout: item)
            }
            return SocialPublishableWorkout(summary: summary)
        }
        return (local + imported).map { item in
            let activity: ATHLTHCoachReadQuery.Activity
            switch item.activity {
            case .running: activity = .running
            case .walking: activity = .walking
            case .strength: activity = .strength
            default: activity = .all
            }
            return ATHLTHCoachReadRecord(id: item.id, activity: activity, date: item.startDate,
                seconds: item.duration, meters: item.distanceMeters, pulse: item.recordedAverageHeartRate)
        }
    }

    @MainActor
    private func generateChatPlan(_ intake: ATHLTHCoachChatPlanIntake, messageID: UUID) {
        guard session.signedIn, conversationOwnerID == session.profile.userID,
              aiConsentApproved, let index = messages.firstIndex(where: { $0.id == messageID }),
              messages[index].planIntake?.submitted == false else { return }
        guard let draft = ATHLTHCoachChatPlanFactory.makeDraft(intake, library: exerciseLibrary.selectableExercises,
            favoriteExerciseIDs: coachFavorites.coachExerciseIDs(for: session.profile.userID),
            excludedExerciseIDs: ATHLTHCoachPreferences.excludedIDs(for: session.profile.userID)) else {
            errorMessage = recoveryAIText("Check the plan choices. No plan was created.", "Kontroller planvalgene. Ingen plan ble opprettet.")
            return
        }
        var submitted = intake
        submitted.submitted = true
        messages[index].planIntake = submitted
        if intake.rememberPreferences == true,
           ATHLTHTrainingProfile.load(userID: session.profile.userID).remembersCoachForms {
            var profile = ATHLTHTrainingProfile.load(userID: session.profile.userID)
            var preferences = profile.coachPreferences ?? ATHLTHCoachPreferences()
            preferences.remember(intake)
            profile.coachPreferences = preferences
            profile.updatedAt = Date()
            profile.save(userID: session.profile.userID)
        }
        messages.append(RecoveryCoachMessage(role: .assistant,
            text: recoveryAIText("Your draft is ready. Open it to review the workouts and choose whether to use it.",
                                 "Planutkastet er klart. Åpne det for å gjennomgå øktene og velge om du vil bruke planen."),
            chatPlanDraft: draft))
        persistConversation()
    }

    @MainActor
    private func generateChatWorkout(_ intake: ATHLTHCoachChatWorkoutIntake, messageID: UUID,
        preferCloud: Bool = false) async {
        let owner = session.profile.userID
        guard !isAsking, session.signedIn, conversationOwnerID == owner, aiConsentApproved,
              messages.first(where: { $0.id == messageID })?.workoutIntake == intake, !intake.submitted else { return }
        isAsking = true
        defer { isAsking = false }
        // PCC is a separately confirmed, non-history-based request.
        let cloudRequested = preferCloud && ATHLTHNetworkAvailability.permitsNetworkAttempt
        let historyAllowed = !preferCloud && intake.forTogether != true && CoachHistoryPermission.isEnabled(userID: owner)
        let eligibleWorkouts = historyAllowed ? health.workouts.filter { workout in
            guard let setting = intake.cardioSetup?.setting, workout.activity == .running || workout.activity == .walking else { return true }
            return workout.isIndoor == (setting != .outdoor)
        } : []
        let evidence = ATHLTHUniversalCoachPolicy.aerobicEvidence(workouts: eligibleWorkouts)
        let library = exerciseLibrary.selectableExercises
        let favorites = coachFavorites.coachExerciseIDs(for: owner)
        let exclusions = ATHLTHCoachPreferences.excludedIDs(for: owner)
        let history = historyAllowed ? strengthWorkout.workoutHistory : []
        let recovery = historyAllowed ? context.muscles : []
        func build(_ options: ATHLTHCoachChatWorkoutIntake) -> [ATHLTHCoachChatWorkoutDraft] {
            ATHLTHCoachChatWorkoutFactory.makeDrafts(options, library: library, history: history,
                aerobicEvidence: evidence, favoriteExerciseIDs: favorites, excludedExerciseIDs: exclusions,
                recoveryMuscles: recovery)
        }
        var drafts = build(intake)
        var selectionProvider: ATHLTHIntelligenceProvider = .rules
        let selectionProviders = ATHLTHIntelligenceRoutingPolicy.workoutSelectionProviders(
            explicitCloudRequest: cloudRequested,
            cloudAvailable: cloudRequested && favorites.isEmpty && exclusions.isEmpty &&
                !intake.hasExerciseConstraints && ATHLTHIntelligenceEngine.isCloudAvailable,
            localAvailable: ATHLTHIntelligenceEngine.isLocalAvailable)
        // Compare only valid complete recipes; deterministic selection is
        // the fallback if model availability, quota or generation fails.
        if drafts.count == 1, intake.alternatives == 1, intake.forTogether != true, intake.treadmillMinutes == nil,
           intake.focus != .recovery, intake.focus != .running, intake.focus != .walking {
            var exploration = intake
            exploration.alternatives = 3
            let extra = build(exploration)
            var pool = drafts
            var signatures = Set(pool.map { Set($0.workout.resolvedWorkoutBlocks.compactMap(\.exerciseID)) })
            for option in extra where pool.count < 3 {
                if signatures.insert(Set(option.workout.resolvedWorkoutBlocks.compactMap(\.exerciseID))).inserted { pool.append(option) }
            }
            let comparable = ATHLTHCoachWorkoutIntentPatch.durationComparableIndices(
                pool.map { $0.workout.durationMinutes }, requested: intake.minutes).map { pool[$0] }
            // Compare viable options even when no AI model is available.
            // Time compatibility is established above; then use shared
            // history-based recipe preferences before a deterministic tie.
            let dose = ATHLTHCoachStrengthComparableHistory.recentMuscleDose(history)
            let successful = ATHLTHCoachStrengthComparableHistory.successfulExerciseKeys(history)
            let ordered = comparable.enumerated().sorted { lhs, rhs in
                let a = ATHLTHUniversalCoachPolicy.strengthRecipePreference(lhs.element.workout,
                    dose: dose, successfulKeys: successful)
                let b = ATHLTHUniversalCoachPolicy.strengthRecipePreference(rhs.element.workout,
                    dose: dose, successfulKeys: successful)
                let aOver = max(0, (lhs.element.personalEstimateMinutes ?? lhs.element.workout.durationMinutes ?? intake.minutes) - intake.minutes)
                let bOver = max(0, (rhs.element.personalEstimateMinutes ?? rhs.element.workout.durationMinutes ?? intake.minutes) - intake.minutes)
                let aScore = a - min(60, aOver * 3)
                let bScore = b - min(60, bOver * 3)
                if aScore != bScore { return aScore > bScore }
                let aTime = abs((lhs.element.workout.durationMinutes ?? 0) - intake.minutes)
                let bTime = abs((rhs.element.workout.durationMinutes ?? 0) - intake.minutes)
                return aTime == bTime ? lhs.offset < rhs.offset : aTime < bTime
            }.map(\.element)
            if let best = ordered.first { drafts = [best] }
            for provider in selectionProviders where provider != .rules {
                guard !Task.isCancelled, session.signedIn, session.profile.userID == owner,
                      conversationOwnerID == owner, aiConsentApproved,
                      RecoveryCoachConsentPreferences.load(userID: owner) != nil else { return }
                let choice: Int?
                if provider == .appleCloud {
                    choice = try? await ATHLTHIntelligenceEngine.cloudWorkoutRecipeChoice(
                        comparable, intent: intake, library: library,
                        explicitCloudRequest: preferCloud, containsHistory: historyAllowed)
                } else {
                    choice = try? await ATHLTHIntelligenceEngine.localWorkoutRecipeChoice(
                        comparable.map(ATHLTHCoachWorkoutIntentPatch.recipeSummary), intent: intake)
                }
                guard !Task.isCancelled else { return }
                if let choice, comparable.indices.contains(choice) {
                    drafts = [comparable[choice]]
                    selectionProvider = provider
                    break
                }
            }
        }
        guard !Task.isCancelled, session.signedIn, session.profile.userID == owner,
              conversationOwnerID == owner, aiConsentApproved,
              RecoveryCoachConsentPreferences.load(userID: owner) != nil,
              !historyAllowed || CoachHistoryPermission.isEnabled(userID: owner),
              let index = messages.firstIndex(where: { $0.id == messageID }),
              messages[index].workoutIntake == intake else { return }
        // Evidence-limited cardio may legitimately collapse distinct requests
        // to the same easy recipe. Show the available valid option rather than
        // force extra intensity merely to fill the requested number.
        let isCardio = intake.focus == .running || intake.focus == .walking
        guard drafts.count == intake.alternatives || (isCardio && !drafts.isEmpty) else {
            errorMessage = intake.cardioSetup?.distanceKilometers != nil
                ? recoveryAIText("The exact distance did not fit the recorded exposure and estimated time budget. Enable Coach History if desired, increase the time budget if appropriate, or choose an easier time-based workout. Route discovery is also available for self-directed routes.",
                    "Distansen passet ikke med registrert løpserfaring og tidsrammen. Aktiver Coach-historikk om ønskelig, juster tidsrammen dersom det passer, eller velg en roligere tidsbasert økt. Du kan også finne en rute for selvvalgt trening.")
                : intake.treadmillMinutes != nil
                ? recoveryAIText("Could not build a launchable treadmill and strength combination within your choices.", "Kunne ikke bygge en startklar kombinasjon av tredemølle og styrke innenfor valgene dine.")
                : intake.hasExerciseConstraints || !intake.activeMuscleGroups.isEmpty
                ? recoveryAIText("The requested exercises or muscle groups could not all be included within the confirmed time, equipment and quality rules. Check exact library names or change the choices.",
                    "Øvelsesønskene eller muskelgruppene kunne ikke alle oppfylles innen valgt tid, utstyr og kvalitetsregler. Kontroller biblioteknavnene eller juster valgene.")
                : recoveryAIText("Not enough distinct suitable library workouts. Change the choices and try again.",
                    "Fant ikke nok forskjellige økter med passende bibliotekøvelser. Juster valgene og prøv igjen.")
            return
        }
        var submitted = intake
        submitted.submitted = true
        messages[index].workoutIntake = submitted
        if intake.rememberPreferences == true,
           ATHLTHTrainingProfile.load(userID: session.profile.userID).remembersCoachForms {
            var profile = ATHLTHTrainingProfile.load(userID: session.profile.userID)
            var preferences = profile.coachPreferences ?? ATHLTHCoachPreferences()
            preferences.remember(intake)
            profile.coachPreferences = preferences
            profile.updatedAt = Date()
            profile.save(userID: session.profile.userID)
        }
        let estimates = drafts.compactMap { $0.workout.durationMinutes }
        let actual = estimates.first ?? 0
        var reply = recoveryAIText("I prepared a workout for your chosen focus and goal. Estimated duration: \(actual) min, including planned rest.",
            "Jeg har laget en økt for valgt fokus og treningsmål. Estimert varighet: \(actual) min, inkludert planlagte pauser.")
        if estimates.count > 1 {
            reply = recoveryAIText("I prepared \(drafts.count) alternatives. Estimated durations: \(estimates.map(String.init).joined(separator: ", ")) min.",
                "Jeg har laget \(drafts.count) alternativer. Estimert varighet: \(estimates.map(String.init).joined(separator: ", ")) min.")
        }
        if drafts.count < intake.alternatives {
            reply += "\n\n" + recoveryAIText("The shared training rules only produced \(drafts.count) distinct suitable options for these choices. I have not added harder alternatives just to fill the list.",
                "De felles treningsreglene fant bare \(drafts.count) ulike passende forslag med disse valgene. Jeg legger ikke til hardere alternativer bare for å fylle listen.")
        }
        if estimates.contains(where: { $0 < intake.minutes - 3 }) {
            let explanation: String
            switch intake.focus {
            case .running, .walking:
                explanation = recoveryAIText("The endurance policy limits the suggested load when training evidence is limited. Build up gradually.",
                    "Utholdenhetsreglene begrenser foreslått belastning når treningsgrunnlaget er begrenset. Bygg opp gradvis.")
            default:
                explanation = recoveryAIText("The exercise selection and recovery budget do not fill the requested time without adding unnecessary volume or pauses.",
                    "Øvelsesvalget og pausene fyller ikke hele den ønskede tiden uten å legge til unødvendig treningsvolum eller pauser.")
            }
            reply += "\n\n" + recoveryAIText("You requested \(intake.minutes) min. ", "Du ba om \(intake.minutes) min. ") + explanation
        }
        if historyAllowed && intake.focus == .running && Calendar.current.isDateInToday(intake.date) {
            let advice = ATHLTHCoachRunningIntelligence.distanceRecommendation(
                kilometers: intake.cardioSetup?.distanceKilometers,
                workouts: health.workouts, context: context,
                indoor: intake.cardioSetup?.setting.map { $0 != .outdoor },
                plannedToday: coachPlannedCountToday(), requestedMinutes: intake.minutes,
                norwegian: ATHLTHLocalization.isNorwegian)
            if advice.walking {
                reply += "\n\n" + advice.reason + " " + recoveryAIText(
                    "This is the running workout you requested, not today's preferred recommendation. Consider an easy walk or rest before confirming.",
                    "Dette er løpeturen du ba om, ikke dagens foretrukne anbefaling. Vurder en rolig gåtur eller hvile før du godkjenner.")
            }
        }
        if historyAllowed && intake.forTogether != true && intake.focus != .running && intake.focus != .walking && intake.focus != .recovery &&
            context.muscles.contains(where: { $0.recoveryPercent < MuscleRecoveryStatus.readyPercent }) {
            reply += "\n\n" + recoveryAIText("Recent muscle load was considered in exercise ranking.", "Nyere muskelbelastning er tatt med i rangeringen av øvelser.")
        }
        if historyAllowed && intake.isStrengthFocus,
           let review = ATHLTHCoachStrengthComparableHistory.latestReview(history: history) {
            reply += "\n\n" + recoveryAIText(
                "Latest comparable strength session: \(review.metTargets) of \(review.comparedExercises) exercises met the recorded rep/load targets and review criteria.",
                "Siste sammenlignbare styrkeøkt: \(review.metTargets) av \(review.comparedExercises) øvelser oppfylte registrerte repetisjons- og belastningsmål samt vurderingskriteriene.")
            if review.needsReview > 0 {
                reply += " " + recoveryAIText("Review load and recovery before increasing difficulty; no automatic increase.",
                    "Vurder belastning og restitusjon før du øker vanskelighetsgraden; ingen automatisk vektøkning.")
            }
        }
        if historyAllowed {
            let calendar = Calendar.current
            let nearby = session.standalonePlannedSessions.filter { workout in
                guard let date = workout.scheduledStart else { return false }
                return abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: intake.date),
                    to: calendar.startOfDay(for: date)).day ?? 99) <= 1
            }
            let plan = ATHLTHCoachTrainingContext.snapshot(activePlan: session.activePlan, goals: [])
            let iso = ISO8601DateFormatter()
            let plannedNearby = plan.upcoming.filter { item in
                guard let date = iso.date(from: item.date) else { return false }
                return abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: intake.date),
                    to: calendar.startOfDay(for: date)).day ?? 99) <= 1
            }
            if !nearby.isEmpty || !plannedNearby.isEmpty {
                reply += "\n\n" + recoveryAIText("You have other planned training around this date. Review the combined workload before adding this proposal. Existing sessions are unchanged.",
                    "Du har annen planlagt trening rundt denne datoen. Vurder samlet belastning før du legger til økten. Eksisterende økter er ikke endret.")
            }
        }
        if !intake.activeMuscleGroups.isEmpty {
            reply += "\n\n" + recoveryAIText("Primary muscle focus: ", "Primært muskelfokus: ") + intake.workoutFocusTitle + "."
        }
        if !intake.activeRegions.isEmpty {
            reply += "\n\n" + recoveryAIText("Exercise emphasis: ", "Øvelsesvalg med vekt på: ") + intake.activeRegions.map(\.title).joined(separator: ", ") + "."
        }
        if intake.hasExerciseConstraints {
            reply += "\n\n" + recoveryAIText("Your exercise requirements were checked against the final recipe.", "Øvelsesønskene dine er kontrollert mot det ferdige øktinnholdet.")
        }
        if selectionProvider == .appleCloud {
            reply += "\n\n" + recoveryAIText("Apple PCC compared quality-checked workout options. ATHLTH determined the training prescription.",
                "Apple PCC sammenlignet kvalitetssikrede øktalternativer. ATHLTH beregnet treningsinnholdet.")
        } else if selectionProvider == .appleLocal {
            reply += "\n\n" + recoveryAIText("Apple Intelligence compared quality-checked exercise options on this device. ATHLTH determined the training prescription.",
                "Apple Intelligence sammenlignet kvalitetssikrede øktalternativer på enheten. ATHLTH beregnet treningsinnholdet.")
        }
        if preferCloud && selectionProvider != .appleCloud {
            reply += "\n\n" + (cloudRequested
                ? recoveryAIText("PCC did not select an option. The local ATHLTH workflow was used instead.",
                    "PCC valgte ikke et alternativ. Den lokale ATHLTH-motoren ble brukt i stedet.")
                : recoveryAIText("No internet connection. The workout was created locally on this device.",
                    "Ingen internettforbindelse. Økten ble laget lokalt på denne enheten."))
        }
        reply += "\n\n" + recoveryAIText("Open the workout to review or customize the actual recipe.", "Åpne økten for å se eller tilpasse det faktiske innholdet.")
        let evidenceIDs = Set(drafts.flatMap { draft in
            ATHLTHUniversalCoachPolicy.generalReferences(mode: ATHLTHCoachMode.classify(
                blocks: draft.workout.resolvedWorkoutBlocks, kind: draft.workout.kind))
        })
        messages.append(RecoveryCoachMessage(role: .assistant, text: reply, workoutDrafts: drafts,
            evidenceIDs: evidenceIDs.sorted(), evidencePolicyVersion: ATHLTHUniversalCoachPolicy.evidenceVersion))
        errorMessage = nil
        persistConversation()
    }

    @ViewBuilder
    private func coachInlinePlanReview(planID: UUID, version: Int?) -> some View {
        if let proposed = session.pendingCoachPlanProposal,
           proposed.planID == planID, proposed.planVersion == version,
           let latestPlan = session.trainingPlan(withID: planID),
           proposed.isStillValid(for: latestPlan) {
            VStack(alignment: .leading, spacing: 11) {
                Label(
                    recoveryAIText("PLAN CHANGE · REVIEW", "PLANENDRING · GJENNOMGANG"),
                    systemImage: "calendar.badge.clock"
                )
                .font(.caption2.weight(.bold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(proposed.headline)
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if !proposed.rationale.isEmpty {
                    Text(proposed.rationale)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                ForEach(proposed.changes) { change in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(change.title)
                            .font(.subheadline.weight(.semibold))
                        Text(change.summary)
                            .font(.caption)
                        if !change.reason.isEmpty {
                            Text(change.reason)
                                .font(.caption2)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 13))
                }
                HStack(spacing: 8) {
                    Button {
                        session.dismissCoachPlanProposal()
                        proposalActionNotice = recoveryAIText(
                            "Proposed changes discarded. Your plan was not changed.",
                            "Endringsforslaget ble forkastet. Planen er ikke endret."
                        )
                    } label: {
                        Text(recoveryAIText("Keep plan", "Behold planen"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        if session.applyCoachPlanProposal(proposed) {
                            proposalActionNotice = recoveryAIText(
                                "Approved changes applied to your plan.",
                                "Godkjente endringer er lagt inn i planen."
                            )
                        } else {
                            proposalActionNotice = recoveryAIText(
                                "The plan changed; nothing was applied. Generate a fresh review.",
                                "Planen er endret; ingenting ble lagret. Be om ny gjennomgang."
                            )
                        }
                    } label: {
                        Text(recoveryAIText("Approve", "Godkjenn"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHPlanDesign.accentInk)
                }
                Text(recoveryAIText(
                    "No change is saved before approval. Changes are checked against the current plan version.",
                    "Ingen endringer lagres uten godkjenning. Forslaget sjekkes mot riktig planversjon."
                ))
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(13)
            .background(.white.opacity(0.98), in: RoundedRectangle(cornerRadius: 19))
        } else {
            Label(recoveryAIText(
                "This plan proposal is no longer active. Request a fresh review.",
                "Dette planforslaget er ikke lenger aktivt. Be om en ny gjennomgang."
            ), systemImage: "clock.arrow.circlepath")
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    @MainActor
    private func respondToPlanChangeRequest(
        _ requestText: String, sharingApproved: Bool
    ) async {
        // An ambiguous edit never changes a workout on its own. Reopen the
        // deterministic review rather than forwarding to an external service.
        appendPrivatePlanReview()
    }

    @MainActor
    private func appendPrivatePlanReview() {
        guard let plan = session.activePlan else {
            messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
                "You have no active training plan to review.", "Du har ingen aktiv treningsplan å gjennomgå.")))
            return
        }
        let findings = ATHLTHPlanReviewAdvisor.inspect(plan)
        messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
            "I found \(findings.count) points to review in your planned schedule. Open the review to see the evidence and available proposals. Your plan has not changed.",
            "Jeg fant \(findings.count) punkter å gjennomgå i planoppsettet. Åpne gjennomgangen for å se grunnlaget og mulige endringer. Planen er ikke endret."),
            localPlanReview: ATHLTHCoachLocalPlanReview(plan: plan)))
    }

    private func normalizedQuestions(
        _ questions: [String]
    ) -> [String] {
        let asked =
            Set(
                messages
                    .filter {
                        $0.role == .user
                    }
                    .suffix(12)
                    .map {
                        $0.text
                            .trimmingCharacters(
                                in:
                                    .whitespacesAndNewlines
                            )
                            .lowercased()
                    }
            )

        var seen = Set<String>()
        var result: [String] = []

        for question in questions {
            let clean =
                question
                    .trimmingCharacters(
                        in:
                            .whitespacesAndNewlines
                    )
            let key =
                clean.lowercased()

            guard !clean.isEmpty,
                  !asked.contains(key),
                  seen.insert(key)
                    .inserted
            else {
                continue
            }

            result.append(clean)

            if result.count == 3 {
                break
            }
        }

        return result
    }

    private func contextAwareQuestions()
        -> [String] {
        var candidates =
            insight.quickQuestions

        if let sleep =
                context.sleepSeconds,
           let baseline =
                context
                    .baselineSleepSeconds,
           baseline > 0,
           sleep <
                baseline * 0.90 {
            candidates.insert(
                recoveryAIText(
                    "How should shorter sleep affect today's training?",
                    "Hvordan bør kortere søvn påvirke treningen i dag?"
                ),
                at: 0
            )
        }

        if let baseline =
                context
                    .chronicWeeklyAverageMinutes,
           baseline > 0,
           context
                .acuteTrainingMinutes >
                baseline * 1.30 {
            candidates.insert(
                recoveryAIText(
                    "Is my recent training load too high?",
                    "Er treningsbelastningen min for høy nå?"
                ),
                at: 0
            )
        }

        if let leastRecovered =
                context.muscles
                    .min(
                        by: {
                            $0.recoveryPercent <
                            $1.recoveryPercent
                        }
                    ),
           leastRecovered
                .recoveryPercent < 70 {
            candidates.insert(
                recoveryAIText(
                    "How should I train around my least recovered muscles?",
                    "Hvordan bør jeg trene med de minst restituerte musklene?"
                ),
                at: 0
            )
        }

        if let stress =
                context.checkIn.stress,
           stress >= 4 {
            candidates.insert(
                recoveryAIText(
                    "Should high stress change today's workout?",
                    "Bør høyt stress endre dagens økt?"
                ),
                at: 0
            )
        }

        candidates.append(
            recoveryAIText(
                "What should I prioritize for better recovery tonight?",
                "Hva bør jeg prioritere for bedre restitusjon i kveld?"
            )
        )
        candidates.append(
            recoveryAIText(
                "What is the most important signal in my data right now?",
                "Hva er det viktigste signalet i dataene mine akkurat nå?"
            )
        )

        return normalizedQuestions(
            candidates
        )
    }

    @MainActor
    private func persistConversation(
        contextSignature:
            String? = nil
    ) {
        guard session.signedIn,
              conversationOwnerID == session.profile.userID else { return }
        guard ATHLTHTrainingProfile.load(userID: session.profile.userID).remembersCoachConversations else { return }
        let signature =
            contextSignature ??
            (
                try? RecoveryAIService
                    .cacheSignature(
                        for: context
                    )
            )

        RecoveryCoachConversationPersistence
            .save(
                RecoveryCoachConversationState(
                    messages: messages,
                    quickQuestions:
                        quickQuestions,
                    contextSignature:
                        signature
                ),
                userID:
                    session.profile
                        .userID
            )
    }

    private var scoreTint:
        Color {
        guard let score =
                context.recoveryScore
        else {
            return .gray
        }

        switch score {
        case 80...:
            return .green
        case 60..<80:
            return .orange
        default:
            return .red
        }
    }

    private var sleepValue:
        String {
        guard let seconds =
                context.sleepSeconds
        else {
            return "—"
        }

        let minutes =
            Int(
                (
                    seconds /
                    60
                )
                .rounded()
            )

        return "\(minutes / 60)\(ATHLTHMetricText.hourUnit) \(minutes % 60)m"
    }

    private var hrvValue:
        String {
        context.hrvMilliseconds
            .map {
                "\(Int($0.rounded())) ms"
            } ??
        "—"
    }

    private var restingHeartRateValue:
        String {
        context.restingHeartRate
            .map {
                "\(Int($0.rounded())) bpm"
            } ??
        "—"
    }

    private var loadValue:
        String {
        let baseline =
            context
                .chronicWeeklyAverageMinutes

        guard let baseline,
              baseline > 0
        else {
            return "\(Int(context.acuteTrainingMinutes.rounded()))m"
        }

        return String(
            format:
                "%.1fx",
            context
                .acuteTrainingMinutes /
            baseline
        )
    }
}
