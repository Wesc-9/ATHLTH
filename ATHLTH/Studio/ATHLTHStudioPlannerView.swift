import SwiftUI

/// Landscape-first overview of the real stored training plan.
/// All edits are delegated to the existing training plan editor; a Studio
/// preview must never silently rewrite scheduled dates or recorded workouts.
struct ATHLTHStudioPlannerView: View {
    var onStartWorkout: ((UUID, UUID) -> Void)? = nil
    var onSendToWatch: ((UUID, UUID) -> Void)? = nil
    var onStartAfter: ((UUID, UUID, TimeInterval) -> Void)? = nil
    var onOpenCoach: (() -> Void)? = nil
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore
    @State private var showingCoachAdaptation = false
    @State private var showingNewPlanBuilder = false
    @State private var selectedDraftID: UUID?
    @State private var resumesPlanDraft = false
    @State private var draftRecords: [ATHLTHPlanDraftRecord] = []
    @State private var showingCoachPlanBuilder = false
    @State private var coachCreatedPlanID: UUID?
    @State private var openedPlanID: UUID?
    @State private var screen: PlanStudioScreen = .home

    private enum PlanStudioScreen {
        case home, editor, myPlans, explorePlans, favoritePlans
    }

    var body: some View {
        VStack(spacing: 0) {
            switch screen {
            case .home:
                planStudioHome
            case .editor:
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Button {
                            screen = .myPlans
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "My plans", norwegian: "Mine planer"
                                ),
                                systemImage: "chevron.left"
                            )
                        }
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHStudioStyle.ink)

                        Spacer()

                        Button {
                            if openedPlanID != nil || session.activePlan != nil {
                                showingCoachAdaptation = true
                            } else {
                                onOpenCoach?()
                            }
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Coach plan editor", norwegian: "Coach planredigering"
                                ),
                                systemImage: "sparkles"
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .foregroundStyle(ATHLTHStudioStyle.ink)
                        .accessibilityIdentifier("athlth-ipad-coach-plan-editor")
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 9)
                    .background(.white.opacity(0.82))

                    ATHLTHStudioPlanCanvasView(
                        onStartWorkout: onStartWorkout,
                        onSendToWatch: onSendToWatch,
                        onStartAfter: onStartAfter,
                        requestedPlanID: openedPlanID
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case .myPlans:
                VStack(spacing: 0) {
                    libraryHeading(
                        ATHLTHLocalization.choose(english: "My plans", norwegian: "Mine planer")
                    )
                    MyTrainingPlansLibraryView(
                        onOpenPlan: { id in
                            openedPlanID = id
                            screen = .editor
                        },
                        onCreatePlan: { openNewPlan() }
                    )
                }
            case .explorePlans:
                VStack(spacing: 0) {
                    libraryHeading(ATHLTHLocalization.choose(
                        english: "Explore plans", norwegian: "Utforsk planer"
                    ))
                    TrainingPlanLibraryView()
                }
            case .favoritePlans:
                VStack(spacing: 0) {
                    libraryHeading(ATHLTHLocalization.choose(
                        english: "Favorite plans", norwegian: "Favorittplaner"
                    ))
                    TrainingPlanLibraryView(favoritePlansOnly: true)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ATHLTHStudioStyle.canvas.ignoresSafeArea())
        .task(id: session.profile.userID) { refreshDrafts() }
        .onChange(of: session.signedIn) { _, _ in refreshDrafts() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !showingNewPlanBuilder { refreshDrafts() }
        }
        .fullScreenCover(isPresented: $showingNewPlanBuilder, onDismiss: refreshDrafts) {
            // One shared goal-first plan flow for iPhone and iPad.
            ATHLTHTrainingPlanBuilderFlow(
                startsAtSourceChoice: false,
                initialAdvanced: true,
                resumesDraftOnAppear: resumesPlanDraft,
                draftID: selectedDraftID,
                onCreated: { id in
                    openedPlanID = id
                    showingNewPlanBuilder = false
                    screen = .editor
                }
            )
            .environment(\.athlthStudioFullscreenEditing, true)
        }
        .sheet(
            isPresented: $showingCoachPlanBuilder.keepingPresentedWhenInactive(scenePhase),
            onDismiss: finishCoachPlanCreation
        ) {
            // The same standalone Coach journey as the shared workout/plan
            // builder. No seed and no singleWorkoutDate means a full plan.
            AIProgramBuilderView(
                mode: .generate,
                onProgramCreatedPlanID: { id in
                    coachCreatedPlanID = id
                }
            )
            .presentationDetents([.large])
        }
        .sheet(isPresented: $showingCoachAdaptation) {
            CoachPlanAdaptationView(planID: openedPlanID ?? session.activePlan?.id)
                .presentationDetents([.large])
        }
    }

    private func libraryHeading(_ title: String) -> some View {
        HStack {
            Button { screen = .home } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Plan Studio", norwegian: "Plan Studio"
                    ),
                    systemImage: "chevron.left"
                )
                .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(ATHLTHStudioStyle.ink)
            Spacer()
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHStudioStyle.ink)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(.white.opacity(0.82))
    }

    private func refreshDrafts() {
        draftRecords = session.signedIn
            ? ATHLTHPlanCreationDraftStore().records(userID: session.profile.userID)
            : []
    }

    private func openNewPlan() {
        selectedDraftID = UUID()
        resumesPlanDraft = false
        showingNewPlanBuilder = true
    }

    private func openDraft(_ record: ATHLTHPlanDraftRecord) {
        selectedDraftID = record.draftID
        resumesPlanDraft = true
        showingNewPlanBuilder = true
    }

    private func openCoachPlanBuilder() {
        coachCreatedPlanID = nil
        showingCoachPlanBuilder = true
    }

    private func finishCoachPlanCreation() {
        guard let id = coachCreatedPlanID else { return }
        coachCreatedPlanID = nil
        // Let Coach complete its own confirmation screen before opening
        // the canonical editor. Cancelling the builder stays on Home.
        openedPlanID = id
        screen = .editor
    }

    private var planStudioHome: some View {
        ATHLTHStudioPlannerHomeView(
            onOpenActivePlan: {
                if let id = session.activePlan?.id {
                    openedPlanID = id
                    screen = .editor
                } else {
                    screen = .myPlans
                }
            },
            onCreatePlan: { openNewPlan() },
            onOpenCoach: openCoachPlanBuilder,
            onOpenMyPlans: { screen = .myPlans },
            onExplorePlans: { screen = .explorePlans },
            onFavoritePlans: { screen = .favoritePlans },
            drafts: draftRecords,
            onOpenDraft: openDraft
        )
    }
}
