import SwiftUI

/// The second-generation Train plan composer. New UI and navigation;
/// existing plan persistence is intentionally preserved.
struct ATHLTHTrainProgramComposerView: View {
    /// Pass false when the user chose "New plan" rather than "Continue".
    var resumesDraftOnAppear = false
    var draftID: UUID? = nil
    var onCreated: ((UUID) -> Void)? = nil

    @AppStorage("athlth.planWorkspace.advancedMode")
    private var advancedMode = false

    /// Preserve existing callers while using one shared plan builder.
    /// No second persistence or scheduling implementation is introduced.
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
