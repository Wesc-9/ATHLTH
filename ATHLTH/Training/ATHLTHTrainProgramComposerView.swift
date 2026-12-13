import SwiftUI

/// Compatibility entry point for the shared training-plan builder.
/// All editing and persistence remain in ATHLTHTrainingPlanBuilderFlow.
struct ATHLTHTrainProgramComposerView: View {
    /// Pass false when the user chose "New plan" rather than "Continue".
    var resumesDraftOnAppear = false
    var draftID: UUID? = nil
    var onCreated: ((UUID) -> Void)? = nil

    @AppStorage("athlth.planWorkspace.advancedMode")
    private var advancedMode = false

    var body: some View {
        ATHLTHTrainingPlanBuilderFlow(
            startsAtSourceChoice: true,
            initialAdvanced: advancedMode,
            resumesDraftOnAppear: resumesDraftOnAppear,
            draftID: draftID,
            onCreated: onCreated
        )
    }
}
