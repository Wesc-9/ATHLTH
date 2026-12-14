#!/usr/bin/env python3
"""Static, deterministic regression gate for ATHLTH Watch visual/power rules.

This is NOT a battery benchmark or screenshot inspection. A real Apple Watch
is required for display-power and runtime validation.
"""
from __future__ import annotations

from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parent.parent
AOD = ROOT / "ATHLTHWatchExtension/WatchTrainingAlwaysOnDashboard.swift"
RUN = ROOT / "ATHLTHWatchExtension/WatchRunWorkoutExperienceView.swift"
WATCH = ROOT / "ATHLTHWatchExtension/WatchWorkoutViews.swift"
POLICY = ROOT / "Shared/ATHLTHAlwaysOnRefreshPolicy.swift"
SPORT = ROOT / "ATHLTHWatchExtension/WatchOtherSportFocusPages.swift"
INTERVAL = ROOT / "ATHLTHWatchExtension/WatchRunIntervalGhostPages.swift"


def check(condition: bool, message: str, failures: list[str]) -> None:
    if condition:
        print(f"PASS  {message}")
    else:
        print(f"FAIL  {message}")
        failures.append(message)


def luminance_channel(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def white_text_on_black_contrast(alpha: float) -> float:
    # Alpha-composited sRGB white over black; relative luminance.
    lum = luminance_channel(alpha)
    return (lum + 0.05) / 0.05


def main() -> int:
    failures: list[str] = []
    home = (ROOT / "ATHLTHWatchExtension/WatchHomeView.swift").read_text()
    handler = home.split("struct ATHLTHWatchNavigationHandler:", 1)[-1].split("\n}", 1)[0]
    intent = (ROOT / "Shared/ATHLTHWatchNavigationIntent.swift").read_text()
    signal = '"athlth.watch.navigation.signal.v1"'
    check(
        signal in handler and signal in intent
        and "onChange(of: navigationSignal)" in handler
        and "onChange(of: scenePhase, initial: true)" in handler
        and "Task.sleep" not in handler
        and "defaults.removeObject(forKey: key)" in handler
        and "timeIntervalSince1970 - date) < 15" in handler,
        "Watch navigation consumes fresh shortcuts on activation or signal without polling",
        failures,
    )
    surfaces = (ROOT / "ATHLTH/Surfaces/ATHLTHSurfaceRuntimeObserver.swift").read_text()
    active = "phoneWorkout.active != nil || strengthWorkout.activeWorkout != nil"
    check(
        f".task(id: {active})" in surfaces
        and f"guard {active} else {{ return }}" in surfaces
        and surfaces.index(f"guard {active}") < surfaces.find("Task.sleep(for: .seconds(5))"),
        "Phone surface timer requires an active recording and keeps its five-second cadence",
        failures,
    )
    aod = AOD.read_text(encoding="utf8")
    run = RUN.read_text(encoding="utf8")
    watch = WATCH.read_text(encoding="utf8")
    policy = POLICY.read_text(encoding="utf8")
    sport = SPORT.read_text(encoding="utf8")
    interval = INTERVAL.read_text(encoding="utf8")

    match = re.search(
        r"loweredWristInterval:\s*TimeInterval\s*=\s*(\d+(?:\.\d+)?)",
        policy,
    )
    interval_seconds = float(match.group(1)) if match else 0
    check(interval_seconds >= 60, "AOD timeline interval >= 60s", failures)

    timeline_occurrences = re.findall(r"TimelineView\s*\(\s*\.periodic\s*\(", aod)
    countdown_occurrences = aod.count(
        "ATHLTHAlwaysOnRefreshPolicy.countdownInterval("
    )
    ghost_occurrences = aod.count(
        "ATHLTHAlwaysOnRefreshPolicy.ghostInterval("
    )
    check(
        len(timeline_occurrences) == 3
        and countdown_occurrences == 2 and ghost_occurrences == 1
        and "criticalCountdownInterval: TimeInterval = 1" in policy,
        "AOD countdown/ghost timelines use phase-aware policy; maximum 1 Hz",
        failures,
    )

    check(
        not re.search(
            r"Timer\.scheduledTimer|Timer\.publish|withAnimation\s*\(|"
            r"\.animation\s*\(|\.repeatForever\s*\(|"
            r"CADisplayLink|onReceive\s*\(",
            aod,
        ),
        "No AOD-owned timer, animation loop or per-second publisher",
        failures,
    )

    check(
        "GeometryReader" in aod
        and "geometry.size.width < 190" in aod
        and "geometry.size.height < 205" in aod
        and aod.count(".minimumScaleFactor(") >= 4,
        "Compact Watch geometry and shrinking main numbers",
        failures,
    )

    check(
        ".background(Color.black)" in aod
        and ".allowsHitTesting(false)" in aod,
        "Dark, noninteractive lowered-wrist surface",
        failures,
    )

    private_start = aod.find("private func privateWorkoutDashboard(")
    private_end = aod.find("private func strengthDashboard(", private_start)
    private_src = aod[private_start:private_end]
    check(
        private_start >= 0
        and private_end > private_start
        and "workout.kind.title" in private_src
        and "workout.elapsedTime" in private_src
        and not re.search(
            r"heartRate|ghost|routeTitle|exerciseName|currentStructuredStep",
            private_src,
            flags=re.IGNORECASE,
        ),
        "Private AOD reveals category and elapsed time, no sensitive metrics",
        failures,
    )

    check(
        "isLuminanceReduced" in run
        and "WatchTrainingAlwaysOnDashboard()" in run
        and "isLuminanceReduced" in watch
        and "WatchTrainingAlwaysOnDashboard()" in watch,
        "Run and other sports use AOD dashboard when wrist is lowered",
        failures,
    )

    check(
        "@ScaledMetric" in sport and "@ScaledMetric" in interval
        and ".accessibilityValue(" in sport
        and ".accessibilityValue(" in interval,
        "Watch sport and interval pages support large type and VoiceOver",
        failures,
    )

    # Test the real least-prominent AOD label's contrast, rather than
    # pinning a previous strong-contrast opacity constant. A legibility
    # improvement must never make this audit fail for the wrong reason.
    # This is not a claim about device brightness or battery life.
    match = re.search(
        r"private var quiet: Color\s*\{\s*"
        r"Color\.white\.opacity\(strongContrast \? ([\d.]+) : ([\d.]+)\)",
        aod,
    )
    strong_alpha = float(match.group(1)) if match else -1
    minimum_alpha = float(match.group(2)) if match else -1
    check(
        0 < minimum_alpha <= strong_alpha <= 1
        and white_text_on_black_contrast(minimum_alpha) >= 4.5,
        "Lowest static white-on-black AOD label passes 4.5:1 contrast",
        failures,
    )

    print(
        "\nSTATIC WATCH VISUAL/POWER AUDIT:",
        "FAILED" if failures else "PASS",
    )
    print(
        "Device screenshots, actual timer presentation, real battery drain, "
        "GPU utilization and Always-On refresh behavior still need hardware."
    )
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
