import SwiftUI

/// Opens the same personal collection views used by TrainingLibraryHomeView.
/// No alternate data source or duplicate library implementation is introduced.
struct ATHLTHPersonalLibraryDestinationView: View {
    let section: ATHLTHPersonalLibrarySection
    let onStartRunning: (RunningWorkoutTemplate) -> Void
    var onOpenPlan: ((UUID) -> Void)? = nil

    @ViewBuilder
    var body: some View {
        switch section {
        case .exercises:
            ExerciseLibraryView(source: .library)

        case .routes:
            ATHLTHStudioLibraryDetailWorkspace {
                RouteLibraryListView(source: .database)
            }

        case .trainingPlans:
            ATHLTHStudioLibraryDetailWorkspace {
                ATHLTHUnifiedPlansLibraryView(onOpenPlan: onOpenPlan)
            }

        case .workouts:
            ATHLTHUnifiedWorkoutsLibraryView(onStartRunning: onStartRunning)
        }
    }
}
