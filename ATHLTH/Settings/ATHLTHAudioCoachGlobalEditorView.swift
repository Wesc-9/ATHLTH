import SwiftUI

/// Global Audio Coach defaults use a staged draft. Editing a profile no longer
/// silently persists each toggle before the athlete chooses Save or Discard.
struct ATHLTHAudioCoachGlobalEditorView: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = AudioCoachDraft()
    @State private var outputPreference: ATHLTHAudioCoachOutputPreference = .automatic
    @State private var loaded = false
    @State private var showingExitConfirmation = false
    var standardActivity: ATHLTHCoachStandardActivity? = nil
    @State private var simpleMode = false

    private var liveDraft: Binding<AudioCoachDraft> {
        Binding(get: { draft }, set: { draft = $0 })
    }

    private var hasUnsavedChanges: Bool {
        guard loaded else { return false }
        var saved = AudioCoachDraft()
        saved.load(from: settings, standardActivity: standardActivity)
        return draft.templateConfiguration() != saved.templateConfiguration() ||
            outputPreference != settings.audioCoachOutputPreference
    }

    private func saveStandardAndClose() {
        if let standardActivity {
            settings.saveActivityStandard(standardActivity, draft: draft)
        } else {
            settings.updateAudioCoachDefaults(from: draft)
        }
        settings.audioCoachOutputPreference = outputPreference
        dismiss()
    }

    private func requestExit() {
        if hasUnsavedChanges {
            showingExitConfirmation = true
        } else {
            dismiss()
        }
    }

    var body: some View {
        ScrollView {
            if loaded {
                VStack(spacing: 12) {
                    Picker(ATHLTHLocalization.choose(english: "Mode", norwegian: "Modus"), selection: $simpleMode) {
                        Text(ATHLTHLocalization.choose(english: "Basic", norwegian: "Enkel")).tag(true)
                        Text(ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("athlth-coach-editor-mode")
                    if standardActivity?.includesStrength == true {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(ATHLTHLocalization.choose(english: "Live Coach suggestions", norwegian: "Live Coach-forslag"),
                                   isOn: Binding(
                                    get: { draft.strengthCues?.shouldOfferLiveSuggestions == true },
                                    set: { enabled in
                                        var cues = draft.strengthCues ?? StrengthAudioCoachConfiguration()
                                        cues.liveSuggestionsEnabled = enabled
                                        draft.strengthCues = cues
                                    }))
                                .tint(ATHLTHPlanDesign.accentInk)
                                .accessibilityIdentifier("athlth-live-coach-default-toggle")
                            Text(ATHLTHLocalization.choose(
                                english: "Adaptive suggestions during strength training. Voice requires Audio Coach. You can change this for a single workout.",
                                norwegian: "Tilpassede forslag under styrketrening. Tale krever Audio Coach. Du kan endre dette for hver økt."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                    if simpleMode {
                        ATHLTHBasicAudioCoachView(draft: liveDraft, availability: standardActivity?.availability ?? .global)
                    } else {
                        ATHLTHAudioCoachActiveListView(
                            draft: liveDraft,
                            showRouteOptions: standardActivity != .strength,
                            showStructuredOptions: true,
                            globalScope: true,
                            triggerAvailability: standardActivity?.availability,
                            outputPreference: $outputPreference
                        )
                        .environment(\.athlthAudioCoachSaveAndClose, { saveStandardAndClose() })
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 110)
            }
        }
        .athlthCoachAddBar()
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            if simpleMode && loaded {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")) {
                        saveStandardAndClose()
                    }
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button(action: requestExit) {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                }
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Back", norwegian: "Tilbake"
                ))
            }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Save Audio Coach changes?",
                norwegian: "Lagre endringene i Audio Coach?"
            ),
            isPresented: $showingExitConfirmation,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Save", norwegian: "Lagre"
            )) {
                saveStandardAndClose()
            }
            Button(ATHLTHLocalization.choose(
                english: "Discard", norwegian: "Forkast"
            ), role: .destructive) {
                dismiss()
            }
            Button(ATHLTHLocalization.choose(
                english: "Cancel", norwegian: "Avbryt"
            ), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Keep your changes or leave the current settings unchanged.",
                norwegian: "Behold endringene, eller gå ut uten å endre lagrede innstillinger."
            ))
        }
        .onAppear {
            guard !loaded else { return }
            draft.load(from: settings, standardActivity: standardActivity)
            outputPreference = settings.audioCoachOutputPreference
            loaded = true
        }
    }
}
