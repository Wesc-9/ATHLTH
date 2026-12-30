#!/usr/bin/env python3
"""Prevent the planner from discarding an existing workout when inviting friends.

The Community entry point may ask for a workout source, but the Settings
menu inside the workout builder must always pass its current draft, including
a new workout whose timeline is still empty.
"""
from pathlib import Path
import re

builder = Path("ATHLTH/Planning/WorkoutTemplateCatalog.swift").read_text()
composer = Path("ATHLTH/Social/TrainTogetherMarketplaceViews.swift").read_text()

# The workout editor now reveals its existing friend strip in place.
assert "onPlanWithFriend: openInlineFriendPlan" in builder
assert "TrainTogetherPostCreateView(" not in builder, "Do not navigate to Train Together from the editor"
assert "inlineFriendPlanSection" in builder and "WorkoutFriendPicker(" in builder
assert "WorkoutSocialModePicker(mode:" in builder
assert "ATHLTHCompetitionMeetingPointPicker(" in builder
assert "libraryBoundSnapshot(id: requiredInitialFriendID != nil ? collaborationWorkoutID : invitation?.id)" in builder
assert "await invite(workout, invitation)" in builder
assert "inlineFriendPlan: onInvitePlannedFriend != nil" in builder
# Basic can legitimately create an open Free Run block when the visible
# timeline is empty. The snapshot must still preserve all authored blocks
# and must not mutate the original timeline just for the invitation.
assert re.search(
    r"(?:let|var)\s+snapshotBlocks\s*:\s*\[WorkoutTemplateBlock\]"
    r"\s*=\s*!studioAdvanced[\s\S]*?blocks\.isEmpty"
    r"[\s\S]*?ATHLTHBasicFreeRunPolicy\.makeOpenRunningBlock\(\)"
    r"[\s\S]*?:\s*blocks",
    builder,
), "Snapshot must preserve edited blocks or create the explicit open Free Run"
assert re.search(
    r"workout\.workoutBlocks\s*=\s*snapshotBlocks\b",
    builder,
), "Snapshot lost workout steps"
assert "workout.spotifyPlaylist = selectedSpotifyPlaylist" in builder, "Snapshot lost Spotify"
assert "workout.gearIDs = Array(selectedWorkoutGearIDs)" in builder, "Snapshot lost gear"

start = composer.find("struct TrainTogetherPostCreateView:")
end = composer.find("struct TrainTogetherMapPlace:", start)
assert start >= 0 and end > start, "Missing Train Together invitation composer"
view = composer[start:end]
assert "_preparedWorkout = State(initialValue: initialWorkout)" in view, (
    "Existing workout must populate invitation composer"
)
assert re.search(r"if preparedWorkout == nil \{\s*(?://[^\n]*\s*)*sourcePage\s*\} else \{", view) and (
    len(re.findall(r"\bsourcePage\b", view)) == 2  # one use and its declaration
), (
    "Source selection must be restricted to entry without an existing workout"
)
assert "preparedWorkoutSummary(preparedWorkout)" in view, (
    "Existing workout must be visible in invitation settings"
)
assert "guard var workout = preparedWorkout else { return }" in view, (
    "Publishing must use the full original workout payload"
)
print("PASS: inline friend selection sends the final, library-bound workout snapshot.")


# Direct Train Together collects logistics before the shared workout editor.
# Keep competition pace controls out of this invitation path and avoid
# accidentally restoring the original profile recipient or a saved route's
# old meeting place when a different friend or venue was selected.
direct_editor = Path("ATHLTH/Planning/AdvancedPlannerView.swift").read_text()
start = direct_editor.index("struct SessionEditorView: View")
end = direct_editor.index("struct LobbyInvitationPacePicker: View", start)
direct_editor = direct_editor[start:end]
assert "LobbyInvitationPacePicker(" not in direct_editor, "Train Together must not offer competition pace"
assert len(re.findall(r'paceMode: "none",\s*paceSeconds: nil', direct_editor)) == 2, (
    "Both Train Together send paths must explicitly disable invitation pace"
)
assert "allowsSolo: directPartnerID == nil" in direct_editor, "Direct invitations require a recipient"
assert "recipient: social.trainingPartners.first { $0.userID == selectedPartnerID }" in direct_editor, (
    "Direct recipient display must follow the selected friend"
)
assert "meetingPoint = chosenPhysical ? chosenMeetingPoint : nil" in direct_editor, (
    "Import must preserve the chosen invitation venue"
)
assert "meetingPoint: selectedPartnerID != nil && physicalMeetup ? meetingPoint : nil" in direct_editor, (
    "A remote invitation must not retain a physical meeting point"
)
assert "guard directPartnerID == nil || hasSelectedWorkoutSource else { return }" in direct_editor, (
    "Do not prepare the full workout editor before direct invitation source selection"
)
print("PASS: Direct Train Together logistics, recipient, pace and deferred preparation.")

# Inline standalone invitations reuse the existing publishing and room handoff.
assert "await finalizeSharedWorkoutAndQueueLobby(workout, inlinePlan: plan)" in direct_editor
assert "invitePartnerToBuild(workout, inlinePlan: inlinePlan)" in direct_editor
assert "let inviteCollaborative = (inlinePlan == nil || directPartnerID != nil) && allowInviteeExercises" in direct_editor
assert "return await publishPlannedGroupWorkout(workout, plan: inlinePlan)" in direct_editor
assert "workout.allowInviteeExercises = directPartnerID == nil || allowInviteeExercises" in direct_editor
assert "workout.meetingPoint = invitePhysical ?" in direct_editor
assert "queuedSharedLobbyWorkout = saved" in direct_editor
picker = Path("ATHLTH/Social/SocialWorkoutViews.swift").read_text()
assert "initiallyExpanded: Bool = false" in picker
assert "mutualOnly && maximumPartners == 1" in picker
print("PASS: inline friend invitation reuses shared room and mutual friend picker.")


# One overview and one detailed editor, never a persistent build-mode preference.
quick = Path("ATHLTH/Planning/QuickStartFlowViews.swift").read_text()
revision = Path("ATHLTH/Social/TrainTogetherLiveDraftRoomView.swift").read_text()
ipad_entry = Path("ATHLTH/Studio/ATHLTHStudioWorkoutEntryView.swift").read_text()
settings_view = Path("ATHLTH/Settings/ATHLTHSettingsView.swift").read_text()
workspace = builder.split("private var studioPlanWorkspace: AnyView {", 1)[1].split("\n    }", 1)[0]
assert workspace.index("workbenchHistoryBar") < workspace.index("plannedStudio")
assert "if " not in workspace and "switch " not in workspace
assert "workoutBuilderToolbarButton" in builder
assert "onSwitchToBasic(snapshot)" not in builder
assert "quickStartFooter(canSave, requiresDetailedExecution" in builder
assert "private enum SessionEditorMode" not in direct_editor
assert "editorModeIndex" not in direct_editor
assert "initialStudioAdvanced:" not in composer
assert "initialStudioAdvanced:" not in revision
assert 'draftContext: "quick-walk-overview"' in quick
strength = Path("ATHLTH/Strength/WorkoutStartOptionsView.swift").read_text()
root = Path("ATHLTH/Views/ProductRootTabView.swift").read_text()
# The strength quick start keeps its setup. Planned workouts, single or from a
# plan, are opened on one page and started by one engine.
assert root.count("WorkoutStartOptionsView(") == 1
assert root.count("ATHLTHPlannedWorkoutPage(") == 2
train = root.split("struct ATHLTHTrainView: View {", 1)[1].split("struct ATHLTHProfileView: View {", 1)[0]
for removed in ("selectedStrengthSession", "pendingPlannedEnduranceWorkout", "beginTrainStandaloneWorkout",
                "sendPreparedWorkout(", "plannedSession:"):
    assert removed not in train, removed
editor = strength.split(".sheet(isPresented: $showingStrengthBuilder)", 1)[1].split(".presentationDetents", 1)[0]
assert "WorkoutTemplateBuilderView(" in editor
assert 'draftContext: "quick-strength-compose-' in editor
assert "initialActivity: .strength" in editor
assert "ATHLTHUnifiedWorkout.editorBlocks(from: configuredSession)" in editor
assert "settings.recordAdvancedSetup(" not in quick
assert "modeSelector" not in ipad_entry
assert "options: WorkoutSetupPreference.allCases" not in settings_view
print("PASS: shared workout overview entry, separate detailed builder and no global workout mode chooser.")
