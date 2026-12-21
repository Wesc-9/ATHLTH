#!/usr/bin/env python3
"""Cheap SwiftUI image-layout regression check (not a visual-device test).

The screenshots from Strength details and ATHLTH Coach demonstrated that an
unbounded aspect-fill image can expand a vertical ScrollView sideways.
Coach now uses an image-free compact header; guard its responsive chat layout
and the remaining artwork surfaces instead.
Legitimate GeometryReader-based or bounded-fill images are deliberately allowed.
"""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "ATHLTH"

# Required source-level invariants for the two real-world iPhone regressions.
# These checks intentionally avoid matching asset names or changing artwork.
REQUIRED = {
    # Coach now uses a compact, image-free header. The old 164 pt
    # aspect-fill photo guard is intentionally obsolete. Chat content
    # must follow the *inspector's* width on the very first render. Using
    # containerRelativeFrame(.horizontal) here used the full iPad canvas
    # before the inspector had a resolved width and caused clipped replies.
    "ATHLTH/Recovery/RecoveryAIViews.swift": (
        r"private struct RecoveryCoachCompactHeader",
        r"struct RecoveryCoachView: View.*?\.frame\(maxWidth:\s*\.infinity,\s*alignment:\s*\.leading\)",
        r"struct RecoveryCoachView: View.*?\.frame\(maxWidth:\s*\.infinity,\s*maxHeight:\s*\.infinity\)",
    ),
    # Strength now delegates its hero to the universal workout summary.
    # Retain the scroll-width guard at the caller and enforce bounded,
    # clipped aspect-fill artwork in the shared implementation itself.
    "ATHLTH/Social/HomeActivityStrengthDetailView.swift": (
        r"private var workoutHeroCard: some View\s*\{\s*ATHLTHWorkoutSummaryHero\(",
        r"\.containerRelativeFrame\(\.horizontal\)",
    ),
    "ATHLTH/Training/ATHLTHUniversalWorkoutSummary.swift": (
        r"struct ATHLTHWorkoutSummaryHero: View.*?GeometryReader\s*\{\s*size\s+in.*?\.frame\(width:\s*size\.size\.width,\s*height:\s*size\.size\.height\)\s*\.clipped\(\)",
    ),
    # Community now has an image-free compact header and a standalone
    # club hub. Guard the actual viewport and all remaining artwork.
    # Restrict image patterns to their own method, so a different card
    # cannot accidentally satisfy a missing bounds check.
    "ATHLTH/Community/ATHLTHCommunityV5View.swift": (
        r"GeometryReader\s*\{\s*viewport\s+in.*?\.frame\(width:\s*min\(viewport\.size\.width,\s*760\)\)",
        r"private func cover\(onArtwork:\s*Bool\)\s*->\s*some View\s*\{(?:(?!\n    private ).)*?\.accessibilityIdentifier\(\"athlth-community-header\"\)",
        r"private var myClubsSection: some View\s*\{(?:(?!\n    private ).)*?\.athlthBoundedFill\(\)\s*\.frame\(width:\s*146,\s*height:\s*62\)",
        r"private func clubRow\((?:(?!\n    private ).)*?\.athlthBoundedFill\(\)(?:(?!\n    private ).)*?\.frame\(width:\s*70,\s*height:\s*70\)\.clipped\(\)",
        r"private var nextGatheringCard: some View\s*\{(?:(?!\n    private ).)*?\.athlthBoundedFill\(\)\s*\.frame\(height:\s*61\)\s*\.frame\(maxWidth:\s*\.infinity\)",
    ),
    "ATHLTH/Social/SocialViews.swift": (
        r"Image\(\"CommunityHero\"\)\s*\.resizable\(\)\s*\.scaledToFill\(\)\s*\.athlthBoundedFill\(\)",
    ),
    # The performance redesign deliberately removes GoalSprint and
    # StrengthPostWorkoutHero from these surfaces. Require compact, bounded
    # image-free record tiles rather than obsolete photo layouts.
    "ATHLTH/Profile/ProfilePerformanceViews.swift": (
        r"private struct ProfileRecordVisualTile: View.*?\.frame\(height: compactPremium \? 94 : 109\)",
        r"private var editorialRunningPRCard:.*?LinearGradient\(",
        r"private var editorialStrengthPRCard:.*?LinearGradient\(",
    ),
    "ATHLTH/Goals/GoalViews.swift": (
        r"private struct GoalPreviewCard.*?\.athlthBoundedFill\(\)",
    ),
    "ATHLTH/Challenges/ChallengeViews.swift": (
        r"private struct ChallengeReviewCard.*?\.athlthBoundedFill\(\)",
    ),
}

def main() -> int:
    errors: list[str] = []
    for relative, patterns in REQUIRED.items():
        path = ROOT / relative
        if not path.exists():
            errors.append(f"Required artwork source is missing: {relative}")
            continue
        source = path.read_text(encoding="utf-8")
        for pattern in patterns:
            if not re.search(pattern, source, re.DOTALL):
                errors.append(f"{relative}: lost responsive artwork guard: {pattern}")

    community = (ROOT / "ATHLTH/Community/ATHLTHCommunityV5View.swift").read_text(encoding="utf-8")
    header = re.search(r"private var cover: some View\s*\{(?:(?!\n    private ).)*", community, re.DOTALL)
    if header and (".scaledToFill()" in header.group() or "ATHLTHArtworkImage(" in header.group()):
        errors.append("Community compact header reintroduced unbounded hero artwork")

    performance = (ROOT / "ATHLTH/Profile/ProfilePerformanceViews.swift").read_text(encoding="utf-8")
    if re.search(r'Image\("(?:GoalSprint|StrengthPostWorkoutHero)"\)', performance):
        errors.append("Performance screen reintroduced background photos into compact record cards")

    # Informational project-wide scan. An image can be safely bounded by
    # an enclosing GeometryReader, so simplistic grep matches aren't build
    # failures; source-specific regressions above *are* failures.
    candidates = []
    scanned = 0
    total_fills = 0
    for path in APP.rglob("*.swift"):
        scanned += 1
        lines = path.read_text(encoding="utf-8").splitlines()
        for index, line in enumerate(lines):
            if ".scaledToFill()" not in line:
                continue
            total_fills += 1
            ahead = "\n".join(lines[index + 1:index + 22])
            max_width = re.search(
                r"\.frame\(\s*(?:(?:height|minHeight|maxHeight)\s*:"
                r"[^)]*\)\s*)?maxWidth\s*:\s*\.infinity",
                ahead,
            )
            if max_width and not (
                ".athlthBoundedFill()" in ahead[:max_width.end()]
                or re.search(r"\.frame\(\s*width\s*:", ahead[:max_width.end()])
                or ".containerRelativeFrame(.horizontal)" in ahead[:max_width.end()]
            ):
                candidates.append(f"{path.relative_to(ROOT)}:{index+1}")

    print(
        f"Aspect-fill layout audit: {scanned} Swift files, "
        f"{total_fills} aspect-fill images, "
        f"{len(candidates)} potential width risks for manual review."
    )
    for location in candidates[:35]:
        print(f"  REVIEW {location}")
    if len(candidates) > 35:
        print(f"  ... and {len(candidates)-35} other potential review locations")

    for message in errors:
        print(f"ERROR {message}")
    if errors:
        return 1
    print("All known responsive hero and preview guards are present.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
