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

start = builder.find("case .planWithFriend:")
end = builder.find("case .spotify:", start)
assert start >= 0 and end > start, "Missing Train Together settings action"
action = builder[start:end]
assert re.search(
    r"TrainTogetherPostCreateView\s*\(\s*"
    r"(?:\/\/[^\n]*\n\s*)*"
    r"initialWorkout:\s*workoutSnapshot\(\)",
    action,
), "Planner must pass the current workout regardless of empty blocks"
assert not re.search(
    r"initialWorkout:\s*blocks\.isEmpty\s*\?\s*nil",
    action,
), "Planner must never reopen workout selection for an existing draft"
# Basic can legitimately create an open Free Run block when the visible
# timeline is empty. The snapshot must still preserve all authored blocks
# and must not mutate the original timeline just for the invitation.
assert re.search(
    r"(?:let|var)\s+snapshotBlocks\s*:\s*\[WorkoutTemplateBlock\]"
    r"\s*=\s*isPlannedWorkout[\s\S]*?blocks\.isEmpty"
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
assert "if preparedWorkout == nil {" in view and "sourceCard" in view, (
    "Source selection must be restricted to entry without an existing workout"
)
assert "preparedWorkoutSummary(preparedWorkout)" in view, (
    "Existing workout must be visible in invitation settings"
)
assert "guard var workout = preparedWorkout else { return }" in view, (
    "Publishing must use the full original workout payload"
)
print("PASS: Train Together from workout Settings reuses the live draft.")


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
assert "$0.userID == selectedPartnerID\n                    },\n                    fallbackTitle:" in direct_editor, (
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
