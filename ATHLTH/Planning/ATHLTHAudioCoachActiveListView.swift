import AVFoundation
import SwiftUI

/// When an Audio Coach editor is embedded inside a workout sheet, its host
/// owns persistence and closing that one sheet. The child supplies the Save
/// action in the toolbar instead of introducing a separate Done button.
private struct ATHLTHAudioCoachSaveAndCloseKey: EnvironmentKey {
    // The shared default is immutable nil; the host supplies a scene-local action.
    nonisolated(unsafe) static let defaultValue: (() -> Void)? = nil
}

private struct ATHLTHAudioCoachApplySelectionAndCloseKey: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    /// Only the per-workout navigation destination supplies this fallback.
    /// Choosing a saved template must not overwrite it or global defaults.
    var athlthAudioCoachApplySelectionAndClose: (() -> Void)? {
        get { self[ATHLTHAudioCoachApplySelectionAndCloseKey.self] }
        set { self[ATHLTHAudioCoachApplySelectionAndCloseKey.self] = newValue }
    }

    var athlthAudioCoachSaveAndClose: (() -> Void)? {
        get { self[ATHLTHAudioCoachSaveAndCloseKey.self] }
        set { self[ATHLTHAudioCoachSaveAndCloseKey.self] = newValue }
    }
}

/// Premium Audio Coach overview with one trigger-first editor for groups
/// and one-trigger standalone commands. Older nested editing flows removed.
private final class ATHLTHCoachCheckpointStorage {
    var value: ATHLTHCoachComposerCheckpoint?
}

struct ATHLTHAudioCoachActiveListView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.athlthAudioCoachSaveAndClose) private var saveAndClose
    @Environment(\.athlthAudioCoachApplySelectionAndClose) private var applySelectionAndClose
    @EnvironmentObject private var settings: AppSettingsStore
    @Binding var draft: AudioCoachDraft
    let showRouteOptions: Bool
    let showStructuredOptions: Bool
    var globalScope: Bool = false
    var triggerAvailability: ATHLTHCoachTriggerAvailability? = nil
    var outputPreference: Binding<ATHLTHAudioCoachOutputPreference>? = nil

    @State private var composerTarget: ATHLTHCoachEditorTarget?
    @State private var countdownRequest: ATHLTHCoachCountdownRequest?
    @State private var countdownAfterComposer = false
    @State private var interruptedComposerTarget: ATHLTHCoachEditorTarget?
    @State private var composerCheckpoint = ATHLTHCoachCheckpointStorage()
    @State private var showingCoachSettings = false
    @State private var showingSaveChoices = false
    @State private var showingDirtyTemplatePrompt = false
    @State private var showingResetStandardPrompt = false
    @State private var baselineConfiguration: WatchAudioCoachConfiguration?
    @State private var selectedTemplateID: UUID?
    @State private var pendingTemplateDestination: TemplateDestination?
    @State private var selectedFromProfiles: TemplateDestination?
    @State private var isNewEmptyTemplate = false
    @State private var showingProfiles = false
    @State private var saveTemplateAfterProfilesDismiss = false
    @State private var showingSaveNewProfile = false
    @State private var creatingBlankTemplate = false
    @State private var profileName = ""
    @State private var selectedProfileName: String?
    @State private var pendingProfileAction: ProfileAction?

    private enum ProfileAction { case delete(UUID) }
    private enum TemplateDestination: Equatable {
        case standard
        case profile(UUID)
        case new
    }

    /// Ignore an involuntary nil written by UIKit while the scene is
    /// inactive. Intentional Done/Save closes the editor explicitly.
    private var stableComposerBinding: Binding<ATHLTHCoachEditorTarget?> {
        Binding(
            get: { composerTarget },
            set: { incoming in
                if incoming == nil && scenePhase != .active { return }
                composerTarget = incoming
            }
        )
    }

    private let bronze = ATHLTHPlanDesign.accentInk
    private let ink = ATHLTHPlanDesign.ink
    private let dim = ATHLTHPlanDesign.secondaryInk

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var settingsCard: some View {
        Button { showingCoachSettings = true } label: {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 12) {
                    Image(systemName: "gearshape")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(ink)
                        .frame(width: 43, height: 43)
                        .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Settings", "Innstillinger"))
                            .font(.headline)
                            .foregroundStyle(ink)
                        Text(tr("Personalize your voice guidance", "Tilpass stemmeveiledningen"))
                            .font(.caption)
                            .foregroundStyle(dim)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(bronze)
                }
                Divider().overlay(ATHLTHTheme.planGoldRule)
                HStack {
                    Label(tr("Talk frequency", "Talefrekvens"), systemImage: "waveform")
                    Spacer()
                    Text(draft.smartPrompts.resolvedTalkFrequency.title)
                        .fontWeight(.semibold)
                }
                HStack {
                    Label(tr("Voice and music", "Stemme og musikk"), systemImage: "speaker.wave.2")
                    Spacer()
                    Text(draft.language.title)
                        .fontWeight(.semibold)
                }
            }
            .font(.subheadline)
            .foregroundStyle(ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(ATHLTHTheme.planGoldRule, lineWidth: 0.8)
            }
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-coach-voice-music-expand")
    }

    private var hasUnsavedTemplateChanges: Bool {
        guard let baselineConfiguration else { return false }
        return draft.templateConfiguration() != baselineConfiguration
    }

    /// Applying an unchanged profile to this workout is different from
    /// editing a reusable template. Keep the compact toolbar label explicit.
    private var workoutSaveTitle: String {
        if !globalScope, draft.enabled, baselineConfiguration != nil,
           !hasUnsavedTemplateChanges, !isNewEmptyTemplate {
            return tr("Use profile", "Bruk profil")
        }
        return tr("Save", "Lagre")
    }

    private var voiceGuidanceToggle: some View {
        Toggle(tr("Voice guidance", "Stemmeveiledning"), isOn: $draft.enabled)
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(ATHLTHTheme.premiumGold)
            .fixedSize()
            .accessibilityIdentifier("athlth-audio-coach-enabled")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Global settings has its own back button in the leading toolbar.
            // Keep the inline switch there; workout sheets use the top bar.
            if globalScope {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Voice guidance", "Stemmeveiledning"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink)
                        Text(draft.enabled
                            ? tr("Coach is on", "Coach er på")
                            : tr("Coach is off", "Coach er av"))
                            .font(.caption)
                            .foregroundStyle(dim)
                    }
                    Spacer(minLength: 0)
                    voiceGuidanceToggle
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 5)
            }

            if draft.enabled {
                ATHLTHAudioCoachCircleOverview(
                    draft: $draft,
                    selectedProfileName: $selectedProfileName,
                    showStructuredOptions: showStructuredOptions,
                    showRouteOptions: showRouteOptions,
                    onEditRule: { id in
                        if let groupID = draft.coachGroups.first(where: {
                            $0.ruleIDs.contains(id)
                        })?.id {
                            composerTarget = .group(groupID)
                        } else {
                            composerTarget = .command(id)
                        }
                    },
                    onEditOption: { option in
                        if option == .scopedCountdowns || option == .intervalRecoveryCountdown {
                            countdownRequest = ATHLTHCoachCountdownRequest(
                                addsFirst: option == .scopedCountdowns
                            )
                        } else {
                            composerTarget = .legacy(option)
                        }
                    },
                    onShowProfiles: { showingProfiles = true },
                    onCreateTemplate: { requestTemplateChange(.new) },
                    onSaveTemplate: { showingSaveChoices = true },
                    onSwitchTemplate: { step in cycleSavedTemplates(step) },
                    previousTemplateName: previousTemplateName,
                    nextTemplateName: nextTemplateName,
                    onResetStandard: { showingResetStandardPrompt = true },
                    isDirty: hasUnsavedTemplateChanges,
                    onAddCommand: { groupID in composerTarget = .group(groupID) },
                    onEditGroupTrigger: { groupID in
                        composerTarget = .group(groupID, editTrigger: true)
                    },
                    onMoveCommand: { token, destination in
                        ATHLTHAudioCoachCommandMoves.move(
                            token, to: destination, draft: &draft
                        )
                    },
                    onAddGroup: { composerTarget = .newGroup() },
                    onAddGeneralCommand: { composerTarget = .newCommand() }
                )
                if draft.strengthCues != nil {
                    ATHLTHSharedStrengthCoachControls(draft: $draft)
                        .padding(17)
                        .background(.white, in: RoundedRectangle(cornerRadius: 19))
                }
            }
            if draft.enabled || globalScope {
                settingsCard
            }
            Text(globalScope
                ? tr("Defaults for new workouts. Saved workouts keep their own settings.",
                     "Standard for nye økter. Lagrede økter beholder sine egne innstillinger.")
                : tr("These choices apply only to this workout. You can save them as a profile.",
                     "Valgene gjelder bare denne økten. Du kan lagre dem som en profil."))
                .font(.caption)
                .foregroundStyle(dim)
                .padding(.horizontal, 4)
        }
        .tint(ATHLTHTheme.premiumGold)
        .toolbar {
            if !globalScope {
                ToolbarItem(placement: .topBarLeading) {
                    voiceGuidanceToggle
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let saveAndClose {
                    // Save the latest bound session state and dismiss only
                    // this Audio Coach sheet, restoring its presenting screen.
                    Button(workoutSaveTitle, action: saveAndClose)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                        .accessibilityIdentifier("athlth-coach-save-top")
                } else if let applySelectionAndClose, !globalScope {
                    Button(workoutSaveTitle) {
                        // applyTemplateDestination establishes a fresh baseline
                        // after choosing Standard or a saved profile. Its bound
                        // configuration is already the current workout choice.
                        // Do not show a template overwrite dialog for selection.
                        if !hasUnsavedTemplateChanges || !draft.enabled {
                            applySelectionAndClose()
                        } else {
                            showingSaveChoices = true
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(bronze)
                    .accessibilityIdentifier("athlth-coach-save-top")
                } else if draft.enabled {
                    // Standalone profile editor retains Save / Save as new.
                    Button(tr("Save", "Lagre")) { showingSaveChoices = true }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                        .accessibilityIdentifier("athlth-coach-save-top")
                }
            }
        }
        .sheet(item: $countdownRequest) { request in
            ATHLTHCoachCountdownEditor(draft: $draft, addsFirst: request.addsFirst)
        }
        .sheet(item: stableComposerBinding, onDismiss: {
            guard countdownAfterComposer else { return }
            countdownAfterComposer = false
            countdownRequest = ATHLTHCoachCountdownRequest()
        }) { target in
            ATHLTHCoachRuleComposer(
                draft: $draft,
                target: target,
                supportsStructured: showStructuredOptions,
                showsRoutes: showRouteOptions,
                triggerAvailability: triggerAvailability ??
                    (globalScope ? .global :
                        .session(hasRoute: showRouteOptions,
                                 structured: showStructuredOptions)),
                onClose: {
                    interruptedComposerTarget = nil
                    composerCheckpoint.value = nil
                    composerTarget = nil
                },
                restoreCheckpoint: composerCheckpoint.value,
                onCheckpoint: { composerCheckpoint.value = $0 },
                onOpenCountdown: {
                    countdownAfterComposer = true
                    interruptedComposerTarget = nil
                    composerCheckpoint.value = nil
                    composerTarget = nil
                }
            )
            .interactiveDismissDisabled()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                interruptedComposerTarget = composerTarget
            } else if composerTarget == nil,
                      let interruptedComposerTarget {
                // Recover just the same editor, never create a new rule.
                Task { @MainActor in
                    await Task.yield()
                    guard composerTarget == nil, scenePhase == .active
                    else { return }
                    composerTarget = interruptedComposerTarget
                }
            }
        }
        .sheet(isPresented: $showingCoachSettings) {
            ATHLTHCoachSettingsSheet(
                initialDraft: draft,
                outputPreference: outputPreference?.wrappedValue,
                globalScope: globalScope,
                onSave: { updated, output in
                    draft = updated
                    if let output { outputPreference?.wrappedValue = output }
                    showingCoachSettings = false
                },
                onCancel: { showingCoachSettings = false }
            )
            .presentationDetents([.large])
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showingSaveNewProfile) { saveNewProfileSheet }
        .sheet(isPresented: $showingProfiles, onDismiss: {
            if saveTemplateAfterProfilesDismiss {
                // Keep template Save / Save as new in the template manager
                // instead of a duplicate top-right Save in the workout.
                saveTemplateAfterProfilesDismiss = false
                showingSaveChoices = true
            } else if let destination = selectedFromProfiles {
                selectedFromProfiles = nil
                requestTemplateChange(destination)
            }
        }) { profilesSheet }
        .confirmationDialog(
            tr("Save this template?", "Lagre denne malen?"),
            isPresented: $showingSaveChoices,
            titleVisibility: .visible
        ) {
            if !isNewEmptyTemplate {
                Button(tr("Save changes", "Lagre endringer")) { saveCurrentTemplate() }
            }
            Button(tr("Save as new", "Lagre som ny")) {
                profileName = isNewEmptyTemplate ? "" : (selectedProfileName ?? "")
                showingSaveNewProfile = true
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        }
        .confirmationDialog(
            tr("Unsaved changes", "Ulagrede endringer"),
            isPresented: $showingDirtyTemplatePrompt,
            titleVisibility: .visible
        ) {
            Button(tr("Save", "Lagre")) {
                saveCurrentTemplate()
                if !isNewEmptyTemplate {
                    if let destination = pendingTemplateDestination {
                        continueTemplateChange(destination)
                    }
                    pendingTemplateDestination = nil
                } else {
                    profileName = ""
                    showingSaveNewProfile = true
                }
            }
            Button(tr("Discard changes", "Forkast endringer"), role: .destructive) {
                if let destination = pendingTemplateDestination {
                    continueTemplateChange(destination)
                }
                pendingTemplateDestination = nil
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {
                pendingTemplateDestination = nil
            }
        } message: {
            Text(tr("Save your changes or discard them before changing templates.",
                    "Lagre eller forkast endringene før du bytter mal."))
        }
        .confirmationDialog(
            tr("Restore Standard?", "Tilbakestille Standard?"),
            isPresented: $showingResetStandardPrompt,
            titleVisibility: .visible
        ) {
            Button(tr("Restore original Standard", "Tilbakestill til opprinnelig Standard"),
                   role: .destructive) {
                let activity = draft.standardActivity
                draft.applySimpleAudioCoach()
                if activity == .walking { draft.announceAveragePace = false }
                if activity?.includesStrength == true {
                    draft.strengthCues = StrengthAudioCoachConfiguration()
                    if activity == .strength {
                        draft.distanceTriggerEnabled = false
                        draft.announceDistance = false
                        draft.announceAveragePace = false
                    }
                }
                selectedProfileName = nil
                selectedTemplateID = nil
                isNewEmptyTemplate = false
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        }
        .onAppear {
            guard baselineConfiguration == nil else { return }
            baselineConfiguration = draft.templateConfiguration()
            if let id = settings.activeAudioCoachProfileID,
               let profile = settings.audioCoachProfiles.first(where: { $0.id == id }),
               profile.configuration == draft.templateConfiguration() {
                selectedTemplateID = id
                selectedProfileName = profile.name
            } else {
                selectedTemplateID = nil
                selectedProfileName = nil
            }
        }
    }

    private func saveCurrentTemplate() {
        if let selectedTemplateID,
           let index = settings.audioCoachProfiles.firstIndex(where: {
               $0.id == selectedTemplateID
           }) {
            settings.audioCoachProfiles[index].configuration = draft.templateConfiguration()
            settings.activeAudioCoachProfileID = selectedTemplateID
        } else if !isNewEmptyTemplate {
            // Standard is the durable, non-deletable default template.
            if let activity = draft.standardActivity {
                settings.saveActivityStandard(activity, draft: draft)
            } else {
                settings.updateAudioCoachDefaults(from: draft)
                settings.activeAudioCoachProfileID = nil
            }
        } else {
            profileName = ""
            showingSaveNewProfile = true
            return
        }
        baselineConfiguration = draft.templateConfiguration()
    }

    private func requestTemplateChange(_ destination: TemplateDestination) {
        if hasUnsavedTemplateChanges {
            pendingTemplateDestination = destination
            showingDirtyTemplatePrompt = true
        } else {
            continueTemplateChange(destination)
        }
    }

    private func continueTemplateChange(_ destination: TemplateDestination) {
        if destination == .new {
            profileName = ""
            creatingBlankTemplate = true
            showingSaveNewProfile = true
        } else {
            applyTemplateDestination(destination)
        }
    }

    // Creation order positions the most recently created template immediately
    // to the left of Standard; earlier personal templates remain on its left.
    private var templateIDsInCircleOrder: [UUID] {
        settings.audioCoachProfiles.map(\.id)
    }

    private var currentTemplateCircleIndex: Int {
        selectedTemplateID.flatMap(templateIDsInCircleOrder.firstIndex(of:))
            ?? templateIDsInCircleOrder.count
    }

    private func titleForTemplate(at index: Int) -> String? {
        guard index >= 0 && index <= templateIDsInCircleOrder.count else { return nil }
        if index == templateIDsInCircleOrder.count {
            return draft.standardActivity.map { "Standard · " + $0.title } ?? "Standard"
        }
        return settings.audioCoachProfiles.first {
            $0.id == templateIDsInCircleOrder[index]
        }?.name
    }

    private var previousTemplateName: String? {
        titleForTemplate(at: currentTemplateCircleIndex - 1)
    }

    private var nextTemplateName: String? {
        titleForTemplate(at: currentTemplateCircleIndex + 1)
    }

    private func cycleSavedTemplates(_ step: Int) {
        let ids = templateIDsInCircleOrder
        let current = currentTemplateCircleIndex
        let next = (current + step + ids.count + 1) % (ids.count + 1)
        requestTemplateChange(next == ids.count ? .standard : .profile(ids[next]))
    }

    private func applyTemplateDestination(_ destination: TemplateDestination) {
        switch destination {
        case .standard:
            var defaults = AudioCoachDraft()
            defaults.load(from: settings, standardActivity: draft.standardActivity)
            draft = defaults
            selectedTemplateID = nil
            selectedProfileName = nil
            isNewEmptyTemplate = false
        case let .profile(id):
            guard let profile = settings.audioCoachProfiles.first(where: {
                $0.id == id
            }) else { return }
            draft.load(profile: profile)
            selectedTemplateID = profile.id
            selectedProfileName = profile.name
            isNewEmptyTemplate = false
        case .new:
            var empty = AudioCoachDraft()
            empty.standardActivity = draft.standardActivity
            if draft.standardActivity?.includesStrength == true {
                empty.strengthCues = .fromSharedCoach(.disabled)
            }
            empty.distanceTriggerEnabled = false
            empty.timeTriggerEnabled = false
            empty.customRules = []
            empty.coachGroups = []
            empty.announceDistance = false
            empty.announceElapsedTime = false
            empty.announceAveragePace = false
            empty.announceClockTime = false
            empty.announceHeartRate = false
            empty.announceRemainingRouteDistance = false
            empty.announceEstimatedRemainingRouteTime = false
            empty.announceCurrentWorkoutStep = false
            empty.announceRemainingStepTime = false
            empty.announceRemainingStepDistance = false
            empty.announceWorkoutStart = false
            empty.announcePauseResume = false
            empty.announceWorkoutComplete = false
            empty.smartPrompts = ATHLTHAudioCoachSmartSettings()
            empty.smartPrompts.motivationEnabled = false
            empty.smartPrompts.randomEncouragementEnabled = false
            empty.smartPrompts.contextualFeedbackEnabled = false
            empty.smartPrompts.announceCurrentHeartRateZone = false
            empty.smartPrompts.targetZoneVoiceAlertsEnabled = false
            empty.smartPrompts.boundaryCountdownRules = []
            empty.smartPrompts.intervalCountdownToRecoverySeconds = nil
            empty.smartPrompts.intervalCountdownFromRecoverySeconds = nil
            empty.language = draft.language
            empty.voiceIdentifier = draft.voiceIdentifier
            draft = empty
            selectedTemplateID = nil
            selectedProfileName = tr("New template", "Ny mal")
            isNewEmptyTemplate = true
        }
        baselineConfiguration = draft.templateConfiguration()
    }

    private var saveNewProfileSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 17) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform")
                        .font(.title2)
                        .foregroundStyle(bronze)
                        .frame(width: 48, height: 48)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Name your template", "Gi malen et navn"))
                            .font(.system(size: 24, weight: .medium, design: .serif))
                            .foregroundStyle(ink)
                        Text(tr("A name is required before creating a template.",
                                "Du må velge et navn før malen opprettes."))
                            .font(.caption)
                            .foregroundStyle(dim)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("TEMPLATE NAME", "MALNAVN"))
                        .font(.caption2.weight(.bold))
                        .tracking(1.4)
                        .foregroundStyle(bronze)
                    TextField(tr("For example: Interval Coach", "F.eks. Intervall Coach"),
                              text: $profileName)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .padding(14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityIdentifier("athlth-coach-template-name")
                }
                Button {
                    let name = String(profileName.trimmingCharacters(
                        in: .whitespacesAndNewlines).prefix(60))
                    guard !name.isEmpty, settings.audioCoachProfiles.count < 30 else { return }
                    if creatingBlankTemplate {
                        applyTemplateDestination(.new)
                    }
                    let profile = ATHLTHAudioCoachProfile(
                        name: name, configuration: draft.templateConfiguration()
                    )
                    settings.audioCoachProfiles.append(profile)
                    settings.activeAudioCoachProfileID = profile.id
                    selectedProfileName = profile.name
                    selectedTemplateID = profile.id
                    isNewEmptyTemplate = false
                    creatingBlankTemplate = false
                    baselineConfiguration = draft.templateConfiguration()
                    profileName = ""
                    showingSaveNewProfile = false
                    if let destination = pendingTemplateDestination {
                        pendingTemplateDestination = nil
                        continueTemplateChange(destination)
                    }
                } label: {
                    Label(
                        creatingBlankTemplate
                            ? tr("Create template", "Opprett mal")
                            : tr("Save as new template", "Lagre som ny mal"),
                        systemImage: "checkmark"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.premiumGold)
                .disabled(profileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          settings.audioCoachProfiles.count >= 30)
                Spacer(minLength: 0)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("New template", "Ny mal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) {
                        showingSaveNewProfile = false
                        creatingBlankTemplate = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private var profilesSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("Your saved templates", "Dine lagrede maler"))
                        .font(.system(size: 25, weight: .regular, design: .serif))
                        .foregroundStyle(ink)
                    Text(tr(
                        "Choose a template. Changes are not lost when switching.",
                        "Velg en mal. Ulagrede endringer beskyttes ved bytte."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(dim)

                    Button {
                        saveTemplateAfterProfilesDismiss = true
                        showingProfiles = false
                    } label: {
                        Label(
                            tr("Save current setup as a template",
                               "Lagre gjeldende oppsett som mal"),
                            systemImage: "square.and.arrow.down"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(bronze)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(
                            ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-coach-save-template-from-profiles")

                    Button {
                        selectedFromProfiles = .standard
                        showingProfiles = false
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "waveform")
                                .foregroundStyle(bronze)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(draft.standardActivity.map { "Standard · " + $0.title } ?? "Standard")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ink)
                                Text(tr("Always available · can be reset",
                                        "Alltid tilgjengelig · kan tilbakestilles"))
                                    .font(.caption)
                                    .foregroundStyle(dim)
                            }
                            Spacer(minLength: 0)
                            if selectedTemplateID == nil && !isNewEmptyTemplate {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(bronze)
                            }
                        }
                        .padding(14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 15))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-coach-select-standard")

                    ForEach(settings.audioCoachProfiles) { profile in
                        HStack(spacing: 9) {
                            Button {
                                selectedFromProfiles = .profile(profile.id)
                                showingProfiles = false
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "square.stack")
                                        .foregroundStyle(bronze)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(profile.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(ink)
                                        Text(profile.configurationSummary)
                                            .font(.caption)
                                            .foregroundStyle(dim)
                                            .lineLimit(2)
                                    }
                                    Spacer()
                                    if selectedTemplateID == profile.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(bronze)
                                    }
                                }
                                .padding(14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Menu {
                                Button(tr("Use template", "Bruk mal")) {
                                    selectedFromProfiles = .profile(profile.id)
                                    showingProfiles = false
                                }
                                Button(tr("Delete saved template", "Slett lagret mal"),
                                       systemImage: "trash", role: .destructive) {
                                    pendingProfileAction = .delete(profile.id)
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(dim)
                                    .frame(width: 40, height: 42)
                            }
                        }
                        .background(.white, in: RoundedRectangle(cornerRadius: 15))
                    }
                    if settings.audioCoachProfiles.isEmpty {
                        Text(tr("No saved personal templates yet.",
                                "Du har ingen lagrede personlige maler ennå."))
                            .font(.caption)
                            .foregroundStyle(dim)
                            .padding(.vertical, 12)
                    }
                }
                .padding(18)
            }
            .scrollIndicators(.hidden)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Saved templates", "Lagrede maler"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { showingProfiles = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .confirmationDialog(
            tr("Delete saved template?", "Slette lagret mal?"),
            isPresented: Binding(
                get: { pendingProfileAction != nil },
                set: { if !$0 { pendingProfileAction = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(tr("Delete template", "Slett mal"), role: .destructive) {
                if case let .delete(id) = pendingProfileAction {
                    settings.audioCoachProfiles.removeAll { $0.id == id }
                    if settings.activeAudioCoachProfileID == id {
                        settings.activeAudioCoachProfileID = nil
                    }
                    if selectedTemplateID == id {
                        selectedTemplateID = nil
                        selectedProfileName = tr("New template", "Ny mal")
                        isNewEmptyTemplate = true
                    }
                }
                pendingProfileAction = nil
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {
                pendingProfileAction = nil
            }
        } message: {
            Text(tr("Only this saved template is deleted. Standard remains available.",
                    "Bare denne lagrede malen slettes. Standard beholdes."))
        }
    }

}


/// Local editing transaction: no group-list invalidation during audio changes.
private struct ATHLTHCoachSettingsSheet: View {
    @State private var draft: AudioCoachDraft
    @State private var output: ATHLTHAudioCoachOutputPreference?
    @State private var page: Page?
    @State private var showingReset = false
    @ObservedObject private var preview = ATHLTHAudioCoachPreviewSpeaker.shared
    @Environment(\.scenePhase) private var scenePhase
    let globalScope: Bool
    let onSave: (AudioCoachDraft, ATHLTHAudioCoachOutputPreference?) -> Void
    let onCancel: () -> Void

    private let ink = ATHLTHPlanDesign.ink
    private let dim = ATHLTHPlanDesign.secondaryInk
    private let bronze = ATHLTHTheme.planGoldInk

    private enum Page: String, Identifiable, Hashable {
        case voice, delivery, music, guidance, device
        var id: String { rawValue }
    }

    init(initialDraft: AudioCoachDraft, outputPreference: ATHLTHAudioCoachOutputPreference?,
         globalScope: Bool,
         onSave: @escaping (AudioCoachDraft, ATHLTHAudioCoachOutputPreference?) -> Void,
         onCancel: @escaping () -> Void) {
        _draft = State(initialValue: initialDraft)
        _output = State(initialValue: outputPreference)
        self.globalScope = globalScope
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    ATHLTHPlanSectionIntro(
                        eyebrow: "AUDIO COACH",
                        title: tr("Your coach", "Din trener"),
                        subtitle: tr("Choose how your coach sounds and when you hear it.", "Velg stemmen, hvordan coachen snakker og hvor ofte du får veiledning."),
                        icon: "waveform"
                    )
                    section(tr("VOICE AND GUIDANCE", "STEMME OG VEILEDNING")) {
                        row(.voice, tr("Language and voice", "Språk og stemme"), "person.wave.2", voiceSummary,
                            detail: tr("Choose and listen to a voice", "Velg og lytt til en stemme"))
                        Divider()
                        row(.delivery, tr("Speaking style", "Snakkestil"), "text.bubble", draft.speechStyle.title,
                            detail: tr("Tone, pace and command names", "Tone, talehastighet og kommandonavn"))
                        Divider()
                        row(.guidance, tr("Guidance", "Veiledning"), "waveform", draft.smartPrompts.resolvedTalkFrequency.title,
                            detail: tr("How often the coach speaks", "Hvor ofte coachen snakker"))
                    }
                    section(tr("SOUND", "LYD")) {
                        row(.music, tr("Volume and music", "Volum og musikk"), "speaker.wave.2", "\(Int((draft.speechVolume * 100).rounded())) %",
                            detail: tr("Choose what happens to your music", "Velg hvordan musikken påvirkes"))
                        if output != nil {
                            Divider()
                            row(.device, tr("Playback device", "Avspillingsenhet"), "applewatch", outputTitle,
                                detail: tr("Phone or watch", "Telefon eller klokke"))
                        }
                    }
                    if globalScope {
                        section(tr("WORKOUT", "TRENING")) {
                            NavigationLink {
                                AthleteFuelView()
                            } label: {
                                HStack {
                                    Label(tr("Fuel and hydration", "Energi og væske"), systemImage: "drop")
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(dim)
                                }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ink)
                                .frame(minHeight: 48)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    section(tr("OTHER", "ANNET")) {
                        Label(tr("Installed Apple voices work offline at no extra cost.", "Installerte Apple-stemmer fungerer uten internett og ekstra kostnad."), systemImage: "checkmark.shield")
                            .font(.caption)
                            .foregroundStyle(dim)
                        Divider()
                        Button { showingReset = true } label: {
                            Label(tr("Reset coach settings", "Tilbakestill coach-innstillinger"), systemImage: "arrow.counterclockwise")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ink)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas)
            .navigationTitle(tr("Coach settings", "Coach-innstillinger"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { preview.stop(); onCancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { preview.stop(); onSave(draft, output) }
                }
            }
            .safeAreaInset(edge: .bottom) { testBar }
            .navigationDestination(item: $page) { selected in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch selected {
                        case .voice: voicePage
                        case .delivery: deliveryPage
                        case .music: musicPage
                        case .guidance: guidancePage
                        case .device: devicePage
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: 650)
                    .frame(maxWidth: .infinity)
                }
                .background(ATHLTHPlanDesign.canvas)
                .navigationTitle(pageTitle(selected))
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .bottom) {
                    if selected == .voice || selected == .delivery || selected == .music {
                        testBar
                    }
                }
            }
            .confirmationDialog(tr("Reset voice settings?", "Tilbakestille lydinnstillinger?"), isPresented: $showingReset, titleVisibility: .visible) {
                Button(tr("Reset", "Tilbakestill"), role: .destructive) { resetSound() }
                Button(tr("Cancel", "Avbryt"), role: .cancel) {}
            } message: {
                Text(tr("Groups, commands and triggers are kept.", "Grupper, kommandoer og triggere beholdes."))
            }
        }
        .tint(ATHLTHTheme.premiumGold)
        .onDisappear { preview.stop() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { preview.stop() } }
        .onChange(of: page) { _, _ in preview.stop() }
    }

    private var voiceSummary: String {
        let name = ATHLTHCoachPreferredSystemVoice.resolve(
            selectedIdentifier: draft.voiceIdentifier, language: draft.language
        )?.name
        return [Optional(draft.language.title), name].compactMap { $0 }.joined(separator: " · ")
    }

    private var testBar: some View {
        VStack(spacing: 6) {
        Button(action: testCoach) {
            Label(preview.isPlaying ? tr("Stop preview", "Stopp lydtest") : tr("Test Audio Coach", "Test Audio Coach"),
                  systemImage: preview.isPlaying ? "stop.fill" : "speaker.wave.2")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(ATHLTHPlanDesign.outgoingMessage, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-coach-test-settings")
        Text(tr("This test plays on iPhone. Apple Watch uses its own voices and may sound different.",
                "Testen spilles på iPhone. Apple Watch bruker sine egne stemmer og kan høres annerledes ut."))
            .font(.caption2)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .frame(maxWidth: 650)
        .frame(maxWidth: .infinity)
        .background(ATHLTHPlanDesign.canvas)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).tracking(1.3).foregroundStyle(bronze)
            VStack(alignment: .leading, spacing: 8, content: content)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(ATHLTHTheme.planGoldRule, lineWidth: 0.8) }
        }
    }

    private func row(_ destination: Page, _ title: String, _ symbol: String, _ value: String, detail: String) -> some View {
        Button { page = destination } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 40, height: 40)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                    Text(value).font(.caption.weight(.medium)).foregroundStyle(bronze)
                    Text(detail).font(.caption).foregroundStyle(dim)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(dim)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlth-coach-settings-" + destination.rawValue)
    }

    private func choice(_ title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                    Text(detail).font(.caption).foregroundStyle(dim)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(selected ? bronze : dim)
            }
            .padding(10)
            .frame(minHeight: 48)
            .background(selected ? ATHLTHPlanDesign.selectedSurface : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func pageTitle(_ page: Page) -> String {
        switch page {
        case .voice: return tr("Language and voice", "Språk og stemme")
        case .delivery: return tr("Speaking style", "Snakkestil")
        case .music: return tr("Sound and music", "Lyd og musikk")
        case .guidance: return tr("Guidance", "Veiledning")
        case .device: return tr("Playback device", "Avspillingsenhet")
        }
    }

    private var voicePage: some View {
        VStack(alignment: .leading, spacing: 16) {
            section(tr("LANGUAGE", "SPRÅK")) {
                ForEach(WatchAudioCoachLanguage.allCases, id: \.rawValue) { language in
                    choice(language.title, detail: language == .system
                           ? tr("Follow the device language", "Følg språket på enheten")
                           : tr("Speak in this language", "Bruk dette talespråket"),
                           selected: draft.language == language) {
                        if draft.language != language {
                            draft.language = language
                            draft.voiceIdentifier = nil
                        }
                    }
                }
                .accessibilityIdentifier("athlth-coach-voice-language")
            }
            section(tr("VOICE", "STEMME")) {
                ATHLTHCoachVoiceChoices(
                    selectedIdentifier: $draft.voiceIdentifier,
                    language: draft.language,
                    speechRate: draft.speechRate,
                    speechVolume: draft.speechVolume,
                    duckOtherAudio: draft.duckOtherAudio,
                    speechStyle: draft.speechStyle,
                    muteOtherAudio: draft.muteOtherAudio
                )
                .accessibilityIdentifier("athlth-coach-unified-voice-list")
            }
        }
    }

    private var deliveryPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            section(tr("PERSONALITY", "PERSONLIGHET")) {
                ForEach(ATHLTHCoachSpeechStyle.allCases) { style in
                    choice(style.title, detail: style.subtitle, selected: draft.speechStyle == style) {
                        draft.speechStyle = style
                    }
                }
            }
            section(tr("SPEAKING SPEED", "TALEHASTIGHET")) {
                HStack {
                    Text(tr("Speed", "Hastighet"))
                    Spacer()
                    Text(draft.speechRate < 0.46 ? tr("Slow", "Rolig") : draft.speechRate > 0.54 ? tr("Fast", "Rask") : tr("Normal", "Normal"))
                        .foregroundStyle(dim)
                }
                .font(.subheadline)
                Slider(value: $draft.speechRate, in: 0.35...0.65, step: 0.01)
                    .tint(ATHLTHTheme.premiumGold)
                    .accessibilityLabel(tr("Speaking speed", "Talehastighet"))
                HStack {
                    Text(tr("Slower", "Roligere"))
                    Spacer()
                    Text(tr("Faster", "Raskere"))
                }
                .font(.caption).foregroundStyle(dim)
            }
            section(tr("COMMANDS", "KOMMANDOER")) {
            Text(tr("Command names", "Kommandonavn")).font(.subheadline.weight(.semibold))
            Text(tr("Set names for all existing custom commands, or edit groups individually.", "Velg navneopplesning for alle eksisterende egendefinerte kommandoer, eller rediger gruppene individuelt."))
                .font(.caption).foregroundStyle(dim)
            HStack {
                Button(tr("Enable all", "Slå på alle")) {
                    ATHLTHCoachSettingsEditing.setCommandNames(true, in: &draft)
                }
                Button(tr("Disable all", "Slå av alle")) {
                    ATHLTHCoachSettingsEditing.setCommandNames(false, in: &draft)
                }
            }
            .buttonStyle(.bordered)
            .disabled(draft.customRules.isEmpty)
            }
        }
    }

    private var musicPage: some View {
        section(tr("VOLUME AND MUSIC", "VOLUM OG MUSIKK")) {
                HStack {
                    Text(tr("Coach volume", "Coachvolum"))
                    Spacer(minLength: 8)
                    Text(String(Int((draft.speechVolume * 100).rounded())) + " %")
                        .monospacedDigit()
                        .foregroundStyle(dim)
                }
                .font(.subheadline)
                Slider(value: $draft.speechVolume, in: 0.2...1, step: 0.05)
                    .tint(ATHLTHTheme.premiumGold)
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity)

            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("While the coach speaks", "Når coachen snakker"))
                    .font(.subheadline.weight(.semibold))
                choice(tr("Keep playing", "Behold musikken"), detail: tr("No volume adjustment", "Ingen endring i musikkvolum"),
                       selected: !draft.duckOtherAudio && !draft.muteOtherAudio) {
                    draft.duckOtherAudio = false
                    draft.muteOtherAudio = false
                }
                choice(tr("Lower volume", "Demp musikken"), detail: tr("Music continues at a lower volume", "Musikken fortsetter med lavere volum"),
                       selected: draft.duckOtherAudio && !draft.muteOtherAudio) {
                    draft.duckOtherAudio = true
                    draft.muteOtherAudio = false
                }
                choice(tr("Pause music", "Sett musikken på pause"), detail: tr("Resume after the cue when supported", "Fortsetter etter beskjeden når spilleren støtter det"),
                       selected: draft.muteOtherAudio) {
                    draft.muteOtherAudio = true
                    draft.duckOtherAudio = false
                }
                .accessibilityIdentifier("athlth-coach-mute-music")
            }

        }
    }

    private var guidancePage: some View {
        VStack(alignment: .leading, spacing: 14) {
            talkFrequencyCard
            section(tr("CONTEXTUAL GUIDANCE", "SITUASJONSBASERT VEILEDNING")) {
                Toggle(tr("Contextual feedback", "Situasjonsbaserte tilbakemeldinger"), isOn: Binding(
                    get: { draft.smartPrompts.isContextualFeedbackEnabled },
                    set: { draft.smartPrompts.contextualFeedbackEnabled = $0 }
                ))
                .tint(ATHLTHTheme.premiumGold)
                Text(tr("Optional feedback based on workout context. Planned cues and target alerts keep their own settings.",
                        "Valgfrie tilbakemeldinger basert på treningssituasjonen. Planlagte beskjeder og målvarsler styres fortsatt separat."))
                    .font(.caption).foregroundStyle(dim)
            }
            section(tr("QUIET TIME AND PRIORITY", "STILLEPERIODE OG PRIORITERING")) {
                Picker(tr("Quiet time after announcements",
                          "Stilleperiode etter varsler"),
                       selection: $draft.guidanceQuietPeriodSeconds) {
                    ForEach([0.0, 5.0, 10.0, 15.0, 30.0], id: \.self) { seconds in
                        Text(String(Int(seconds)) + " s").tag(seconds)
                    }
                }
                .pickerStyle(.menu)
                Text(tr("Important alerts take precedence over routine messages.", "Viktige varsler prioriteres foran vanlige meldinger."))
                    .font(.caption).foregroundStyle(dim)
            }
        }
    }

    private var talkFrequencyCard: some View {
        section(tr("TALK FREQUENCY", "TALEFREKVENS")) {
            ForEach(ATHLTHCoachTalkFrequency.allCases) { frequency in
                choice(frequency.title, detail: frequency.detail,
                       selected: draft.smartPrompts.resolvedTalkFrequency == frequency) {
                    draft.smartPrompts.talkFrequency = frequency
                }
            }
            .accessibilityIdentifier("athlth-coach-talk-frequency")
            Text(tr("Your own triggers, countdowns and target alerts are unchanged.",
                    "Dine egne triggere, nedtellinger og målvarsler endres ikke."))
                .font(.caption2)
                .foregroundStyle(dim)
        }

    }



    private var outputTitle: String {
        switch output {
        case .iPhone: return "iPhone"
        case .appleWatch: return "Apple Watch"
        default: return tr("Automatic", "Automatisk")
        }
    }

    private var devicePage: some View {
        section(tr("OUTPUT", "AVSPILLINGSENHET")) {
            Picker(tr("Output", "Avspillingsenhet"), selection: Binding(
                get: { output ?? .automatic }, set: { output = $0 }
            )) {
                Text(tr("Automatic", "Automatisk")).tag(ATHLTHAudioCoachOutputPreference.automatic)
                Text("iPhone").tag(ATHLTHAudioCoachOutputPreference.iPhone)
                Text("Apple Watch").tag(ATHLTHAudioCoachOutputPreference.appleWatch)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("athlth-coach-audio-output")
            Text(tr("Automatic chooses the available playback device. If the connection drops, the coach can switch devices.", "Automatisk velger tilgjengelig avspillingsenhet. Ved brutt forbindelse kan coachen bytte enhet."))
                .font(.caption).foregroundStyle(dim)
        }
    }

    private func testCoach() {
        if preview.isPlaying { preview.stop(); return }
        preview.speak(
            language: draft.language, voiceIdentifier: draft.voiceIdentifier,
            speechRate: draft.speechRate, speechVolume: draft.speechVolume,
            duckOtherAudio: draft.duckOtherAudio, speechStyle: draft.speechStyle,
            muteOtherAudio: draft.muteOtherAudio
        )
    }

    private func resetSound() {
        ATHLTHCoachSettingsEditing.resetSound(in: &draft)
        if output != nil { output = .automatic }
    }
}

/// Pure value edits; the containing sheet decides whether to commit or discard.
@MainActor
enum ATHLTHCoachSettingsEditing {
    static func setCommandNames(_ enabled: Bool, in draft: inout AudioCoachDraft) {
        for index in draft.customRules.indices {
            draft.customRules[index].announceCommandName = enabled ? true : nil
        }
    }

    static func resetSound(in draft: inout AudioCoachDraft) {
        let defaults = AudioCoachDraft()
        draft.language = defaults.language
        draft.voiceIdentifier = defaults.voiceIdentifier
        draft.speechRate = defaults.speechRate
        draft.speechVolume = defaults.speechVolume
        draft.speechStyle = defaults.speechStyle
        draft.duckOtherAudio = defaults.duckOtherAudio
        draft.muteOtherAudio = defaults.muteOtherAudio
        draft.guidanceQuietPeriodSeconds = defaults.guidanceQuietPeriodSeconds
        draft.smartPrompts.talkFrequency = defaults.smartPrompts.talkFrequency
    }
}
