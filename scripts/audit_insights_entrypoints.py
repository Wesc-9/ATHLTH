#!/usr/bin/env python3
"""Guard the real ATHLTH Insights root, preview routes and reference content.

Regression prevented: production tab 2 once displayed ATHLTHRecoveryView while
the replacement ATHLTHInsightsView existed but was not mounted. The compatibility
preview had Train and Insights in the wrong order, masking the issue in smoke
screenshots. Retire the old Recovery screen; Readiness explanations stay in a modern sheet.
"""
from __future__ import annotations

from pathlib import Path
import re
import sys


def fail(message: str) -> None:
    raise SystemExit(f"INSIGHTS ROUTING ERROR: {message}")


def between(source: str, left: str, right: str) -> str:
    if source.count(left) != 1:
        fail(f"Expected exactly one opening marker: {left!r}")
    _, remainder = source.split(left, 1)
    if right not in remainder:
        fail(f"Missing closing marker after {left!r}: {right!r}")
    return remainder.split(right, 1)[0]


def section_for_case(source: str, case: int, next_case: int | None = None) -> str:
    pattern = rf"(?m)^\s*case {case}:\s*$"
    locations = list(re.finditer(pattern, source))
    if len(locations) != 1:
        fail(f"Expected one case {case} in preview routing, found {len(locations)}")
    start = locations[0].end()
    next_match = (
        re.search(rf"(?m)^\s*case {next_case}:\s*$", source[start:])
        if next_case is not None
        else re.search(r"(?m)^\s*default:\s*$", source[start:])
    )
    if not next_match:
        fail(f"Cannot find the end of compatibility case {case}")
    return source[start : start + next_match.start()]


root = Path("ATHLTH/Views/ProductRootTabView.swift").read_text()
preview = Path("ATHLTH/App/ATHLTHApp.swift").read_text()
insights = Path("ATHLTH/Insights/ATHLTHInsightsView.swift").read_text()
sections = Path("ATHLTH/Insights/ATHLTHInsightsPremiumSections.swift").read_text()

# Inspect only the real root TabView: a Recovery destination inside a detail
# sheet must not be misclassified as a legacy main route.
production = between(root, "struct ProductRootTabView: View {", "struct ATHLTHHomeView: View {")
if "TabView(selection: $selectedTab)" not in production:
    fail("Production TabView not found")
tab_body = between(production, "TabView(selection: $selectedTab) {", ".tag(2)")
if "ATHLTHInsightsView(" not in tab_body:
    fail("Production tab 2 must mount ATHLTHInsightsView")
if "ATHLTHRecoveryView(" in tab_body:
    fail("Legacy Recovery view has returned as a root tab")
if "isActive: selectedTab == 2" not in tab_body:
    fail("Insights must load Health data only while active")

# Previews are used to generate screenshots on different iPhones/iPads.
# These were previously swapped and could pass checks for the wrong UI.
preview_body = between(
    preview, "private struct ATHLTHCompatibilityPreviewRootView: View {",
    "private struct ATHLTHLaunchGateView: View {",
)
if "ATHLTHRecoveryView(" in preview_body:
    fail("Preview still opens legacy Recovery as a root tab")
one = section_for_case(preview_body, 1, 2)
two = section_for_case(preview_body, 2, 3)
if "ATHLTHTrainView(" not in one or "ATHLTHInsightsView(" in one:
    fail("Preview tab 1 must be Train")
if "ATHLTHInsightsView(" not in two or "ATHLTHTrainView(" in two:
    fail("Preview tab 2 must be Insights")
if "AnyView(ProductRootTabView())" not in preview:
    fail("Authenticated production root no longer uses ProductRootTabView")

# Both image-led sections must paint from the very top of the device.
# Regression: the root ScrollView began below the Dynamic Island while the
# cover still rounded its upper corners, leaving a pale horizontal strip.
train_cover = Path("ATHLTH/Training/ATHLTHTrainTodayCoverView.swift").read_text()
if "edges: section == .today ? .top : []" not in root or (
    ".ignoresSafeArea(.container, edges: section == .today ? .top : [])"
    not in root
):
    fail("Train Today ScrollView must ignore the top safe area")
if "ATHLTHCoverSafeArea.statusBarTop" not in train_cover:
    fail("Train cover must reserve safe space for the Dynamic Island controls")
if "topLeading: 0" not in train_cover:
    fail("Train cover cannot clip the artwork with rounded top corners")
if "ATHLTHPinnedHeroLayout(" in insights:
    fail("Insights must share Train's single scrolling cover/card layout")
if ".ignoresSafeArea(.container, edges: .top)" not in insights:
    fail("Insights ScrollView must paint artwork through the status bar")
if "ATHLTHCoverSafeArea.statusBarTop" not in insights:
    fail("Insights cover must keep tab controls below status bar")
# Insights is one page: today's form, muscle recovery, load, recovery and at
# most two findings. Progress over time lives in Train > Progress.
cards = between(insights, "private var cards: some View {", "private func ")
order = [
    "readinessOverviewCard",
    "muscleRecoveryCard",
    "ATHLTHInsightsLoadCard(",
    "ATHLTHInsightsRecoveryCard(",
    "ATHLTHPersonalInsightsView(",
    "ATHLTHInsightsHealthLibraryEntry(",
]
for token in order:
    if cards.count(token) != 1:
        fail(f"Insights must show this card exactly once: {token}")
if [cards.index(token) for token in order] != sorted(cards.index(token) for token in order):
    fail("Insights cards are out of order; muscle recovery follows today's form")
if insights.count("{ cards }") < 2:
    fail("iPhone and iPad must share the same Insights cards")
for token in (
    "ATHLTHInsightsCoverHero(",
    "ATHLTHInsightsMuscleCard(statuses: muscleRecoveryStatuses,",
    "sorenessRatings: checkInStore.todayRatings",
    "onSoreness:",
    "ATHLTHInsightsLoadSummary.make(",
    "recoveryTrendSnapshot(days: 28)",
    "ATHLTHReadinessExplanationSheet(",
):
    if token not in insights:
        fail(f"Required Insights element or data route is missing: {token}")
for retired in ("selectedSection", "ATHLTHInsightsNavigation(", "ATHLTHInsightsWhatIfView("):
    if retired in insights:
        fail(f"Insights must stay one page without tabs: {retired}")
progress = Path("ATHLTH/Training/ATHLTHTrainProgressReferenceView.swift").read_text()
if "ATHLTHTrainingDetailsCard()" not in progress:
    fail("Running comparison, effort and tempo must be available in Train > Progress")
load_card = Path("ATHLTH/Insights/ATHLTHInsightsLoadCard.swift").read_text()
if "insightHeartRateZoneDistribution(" not in load_card:
    fail("The hard share must come from measured heart-rate zones")
health_manager = Path("ATHLTH/Health/HealthKitManager.swift").read_text()
for required in (
    "func insightHeartRateZoneDistribution(",
    "fetchHeartRateSamplesForInsight(",
    "fetchWorkouts(",
):
    if required not in health_manager:
        fail(f"Measured zone data flow missing: {required}")

for obsolete in (
    "ATHLTHInsightReferenceMetric",
    "ATHLTHInsightsReferenceSignalCard",
    "ATHLTHInsightsReferenceLoadCard",
    "ATHLTHInsightsReferenceTimeCard",
    "ATHLTHInsightsTrainingWeekCard",
):
    if obsolete in insights + sections:
        fail(f"Retired Insights component has returned: {obsolete}")
for token in (
    "RecoveryTrendSnapshot",
    "ATHLTHTrainingWeekReview.calculate(workouts",
    "ATHLTHInsightsRecordedSummary.calculate(workouts",
    "RecoveryTrainingLoadSummary", "RecoverySorenessStore",
):
    if token not in insights:
        fail(f"Required real-data dependency missing: {token}")

print("PASS: production and preview tab 2 both use the reference Insights view.")
if "struct ATHLTHRecoveryView: View" in root or "ATHLTHRecoveryView(" in insights:
    fail("The obsolete Recovery/Insights view or route must stay removed")
for token in (
    "regionTints: tints", "onRegionTap:", "static func rows(", "return groups.map",
    "percent: status.map(percent) ?? 100", "hasEvidence: status != nil",
    "ATHLTHMuscleRecoveryPresentation.rows(statuses)", "ForEach(rows)",
    "status.readinessScore", "readyGroups(", "restingGroups(",
):
    if token not in sections:
        fail(f"Shared muscle recovery presentation missing: {token}")
if "RecoveryDerivedSnapshotBuilder.build(" not in insights:
    fail("Insights must consume the shared recovery engine")
recovery = Path("ATHLTH/Recovery/RecoverySupport.swift").read_text()
if "static let historyDays = 14" not in recovery:
    fail("Muscle recovery must use the approved 14-day history")
print("PASS: obsolete Recovery screen removed; readiness opens a local factor explanation.")
print("PASS: one page shows readiness, muscle recovery, load and recovery without duplicates.")
