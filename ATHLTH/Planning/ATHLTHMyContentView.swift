import SwiftUI

/// The athlete's own plans, workouts, exercises and routes: four large cards
/// that open the matching Mine list.
struct ATHLTHMyContentView<Destination: View>: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore
    /// Main sections saved as exercises are read from the device once.
    @State private var savedSections = 0

    @ViewBuilder let destination: (LibraryFavoriteKind) -> Destination

    var body: some View {
        ScrollView {
            ATHLTHEvenGrid(minimumWidth: 320, spacing: 14) {
                ForEach(LibraryFavoriteKind.allCases) { kind in
                    NavigationLink { destination(kind) } label: {
                        ATHLTHMyContentCard(kind: kind, count: count(kind))
                    }
                    .buttonStyle(ATHLTHMyContentPressStyle())
                    .accessibilityIdentifier("athlth-my-content-" + kind.rawValue)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            // Preserve room for the floating Train tab bar.
            .padding(.bottom, 118)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "My content", norwegian: "Mitt innhold"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            savedSections = ATHLTHCompoundExerciseCatalog.build(
                running: [], workoutCatalog: [],
                saved: ATHLTHWorkoutMainSectionLibrary.explicitExercises(userID: session.profile.userID)
            ).filter(\.isPersonal).count
        }
    }

    /// The same items as the list behind each card.
    private func count(_ kind: LibraryFavoriteKind) -> Int {
        switch kind {
        case .plan:
            let hidden = ATHLTHPersonalPlanLinks.projection(
                scheduledIDs: Set(session.trainingPlans.map(\.id)),
                templates: session.planTemplates.map { (id: $0.id, tags: $0.tags) },
                favoriteIDs: []
            ).hiddenCopyIDs
            let templates = session.planTemplates.filter { !hidden.contains($0.id) }
            return (templates + session.trainingPlans).filter {
                !ATHLTHClubPlanSeparation.isHiddenFromPersonalLibrary($0) &&
                !social.isMarketplaceCreatorBlocked($0.sharedSourceOwnerID)
            }.count
        case .workout:
            return runningLibrary.customTemplates.count + session.personalWorkoutTemplates.filter {
                !social.isMarketplaceCreatorBlocked($0.sharedSourceOwnerID)
            }.count
        case .exercise:
            return savedSections + exerciseLibrary.customExercises.filter {
                !social.isMarketplaceCreatorBlocked($0.exercise.originalCreatorID ?? $0.exercise.ownerID)
            }.count
        case .route:
            return session.libraryRoutes.filter {
                !social.isMarketplaceCreatorBlocked($0.sharedSourceOwnerID ?? $0.ownerID)
            }.count
        }
    }
}

extension LibraryFavoriteKind {
    static let myContentPixelWidth: CGFloat = 1_200

    /// The picture on the kind's card, and the part that must stay visible.
    var myContentArtwork: (name: String, focus: UnitPoint) {
        switch self {
        case .plan: ("GoalConsistency", UnitPoint(x: 1, y: 0.55))
        case .workout: ("GoalRunning", UnitPoint(x: 0.9, y: 0.35))
        case .exercise: ("StrengthQuickHero", UnitPoint(x: 0.5, y: 0.35))
        case .route: ("GoalAdventure", UnitPoint(x: 1, y: 0.35))
        }
    }
}

enum ATHLTHMyContentCopy {
    static func amount(_ count: Int, of kind: LibraryFavoriteKind) -> String {
        guard count > 0 else {
            return ATHLTHLocalization.choose(english: "Nothing here yet", norwegian: "Ingenting her ennå")
        }
        let word: String
        switch kind {
        case .plan:
            word = ATHLTHLocalization.choose(english: count == 1 ? "plan" : "plans", norwegian: count == 1 ? "plan" : "planer")
        case .workout:
            word = ATHLTHLocalization.choose(english: count == 1 ? "workout" : "workouts", norwegian: count == 1 ? "økt" : "økter")
        case .exercise:
            word = ATHLTHLocalization.choose(english: count == 1 ? "exercise" : "exercises", norwegian: count == 1 ? "øvelse" : "øvelser")
        case .route:
            word = ATHLTHLocalization.choose(english: count == 1 ? "route" : "routes", norwegian: count == 1 ? "rute" : "ruter")
        }
        return "\(count) " + word
    }
}

private struct ATHLTHMyContentCard: View {
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 29

    let kind: LibraryFavoriteKind
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Spacer(minLength: 0)
            Text(kind.title)
                .font(.system(size: titleSize, weight: .semibold, design: .serif))
                .foregroundStyle(Color.white)
            Text(ATHLTHMyContentCopy.amount(count, of: kind))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.white.opacity(0.88))
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .bottomLeading)
        .background {
            GeometryReader { proxy in
                LibraryHubArtwork(name: kind.myContentArtwork.name, size: proxy.size,
                                  focus: kind.myContentArtwork.focus,
                                  maxPixelWidth: LibraryFavoriteKind.myContentPixelWidth)
            }
            .overlay {
                // Keeps the words readable on any picture.
                LinearGradient(stops: [
                    .init(color: ATHLTHTheme.accentDeep.opacity(0.88), location: 0),
                    .init(color: ATHLTHTheme.accentDeep.opacity(0.55), location: 0.42),
                    .init(color: ATHLTHTheme.accentDeep.opacity(0.04), location: 0.85)
                ], startPoint: .leading, endPoint: .trailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct ATHLTHMyContentPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
