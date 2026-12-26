#!/usr/bin/env bash
# Reuse the single canonical iPad smoke suite from both CI entrypoints.
# Do not build the app here: pass ATHLTH_IPAD_SMOKE_APP from the build job.
set -euo pipefail

# Log every CoreSimulator transition, and fail an individual stuck command
# rather than silently consuming the entire runner's job timeout.
simctl_bounded() {
  local step="$1" seconds="$2"
  shift 2
  python3 - "$step" "$seconds" "$@" <<'PY'
import os, subprocess, sys
step = sys.argv[1]
timeout = int(sys.argv[2])
command = ["xcrun", "simctl", *sys.argv[3:]]
print(f"::notice::iPad simulator: {step} (limit {timeout}s)", file=sys.stderr, flush=True)
try:
    result = subprocess.run(
        command, capture_output=True, text=True, timeout=timeout, check=False
    )
except subprocess.TimeoutExpired:
    level = "warning" if os.environ.get("ATHLTH_RETRY_LOG_TIMEOUT") == "1" else "error"
    print(f"::{level}::iPad simulator timed out at: {step} after {timeout}s", file=sys.stderr, flush=True)
    raise SystemExit(124)
if result.stdout:
    print(result.stdout, end="", flush=True)
if result.stderr:
    print(result.stderr, end="", file=sys.stderr, flush=True)
if result.returncode:
    print(f"::error::iPad simulator: {step} failed ({result.returncode})", file=sys.stderr, flush=True)
raise SystemExit(result.returncode)
PY
}

# Unified log reads occasionally stall on hosted simulators even after
# the app has rendered. Retry ONLY a command timeout, against the same
# device and PID predicate. Never retry or waive a missing appearance marker.
simctl_verify_log() {
  local step="$1" seconds="$2" result
  shift 2
  if ATHLTH_RETRY_LOG_TIMEOUT=1 simctl_bounded "$step (attempt 1)" "$seconds" "$@"; then
    return 0
  else
    result=$?
  fi
  if [ "$result" -ne 124 ]; then return "$result"; fi
  echo "::warning::Retrying timed-out iPad log query: $step" >&2
  sleep 2
  simctl_bounded "$step (attempt 2)" "$((seconds + 25))" "$@"
}

# Use an existing available iPad before creating another CoreSimulator.
# Device selection is read-only and each command has a hard timeout.
select_registered_ipad() {
  python3 - "$1" <<'PY'
import subprocess, sys
try:
    listed = subprocess.run(["xcrun", "simctl", "list", "devices", "available", "-j"],
                            capture_output=True, text=True, check=True, timeout=40)
    found = subprocess.run([sys.executable, "scripts/select_ipad_simulators.py",
                            "--size", sys.argv[1]], input=listed.stdout,
                           capture_output=True, text=True, timeout=12)
except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
    print(f"::warning::Existing iPad discovery failed: {error}", file=sys.stderr)
    raise SystemExit(1)
if found.stderr:
    print(found.stderr, end="", file=sys.stderr)
if found.returncode or not found.stdout.strip():
    raise SystemExit(1)
print(found.stdout.strip())
PY
}

# Prefer iPad models that can actually be created by the installed runtime.
# simctl lists new models even when the local iOS runtime rejects them (403).
create_compatible_ipad() {
  python3 - "$1" "$2" <<'PY'
import json, re, subprocess, sys
size, name = int(sys.argv[1]), sys.argv[2]
def listing(kind):
    result = subprocess.run(["xcrun", "simctl", "list", kind, "-j"],
                            capture_output=True, text=True, check=True, timeout=35)
    return json.loads(result.stdout)
runtimes = [r for r in listing("runtimes").get("runtimes", [])
            if r.get("isAvailable") and
            re.search(r"\.SimRuntime\.iOS-\d+(?:-\d+)*$", r.get("identifier", ""))]
def version(r):
    parts = [int(x) for x in str(r.get("version", "0")).split(".") if x.isdigit()]
    return tuple((parts + [0, 0, 0])[:3])
runtimes.sort(key=version, reverse=True)
preferred = (
    ["iPad Pro 11-inch (M4)", "iPad Air 11-inch (M3)",
     "iPad Air 11-inch (M2)", "iPad (A16)",
     "iPad (10th generation)", "iPad Pro 11-inch (M5)"]
    if size == 11 else
    ["iPad Pro 13-inch (M4)", "iPad Air 13-inch (M3)",
     "iPad Air 13-inch (M2)", "iPad Pro 13-inch (M5)"]
)
devices = [
    d for d in listing("devicetypes").get("devicetypes", [])
    if d.get("name", "").startswith("iPad") and (
        ("11-inch" in d["name"] or "11 inch" in d["name"] or
         d["name"] in ("iPad (A16)", "iPad (10th generation)"))
        if size == 11 else
        ("13-inch" in d["name"] or "13 inch" in d["name"])
    )
]
rank = {name: idx for idx, name in enumerate(preferred)}
devices.sort(key=lambda d: (rank.get(d["name"], len(preferred)), d["name"]))
if not devices:
    print(f"::warning::No {size}-inch iPad type installed", file=sys.stderr)
    sys.exit(66)
if not runtimes:
    print("::error::No iOS runtime is available", file=sys.stderr)
    sys.exit(67)
for runtime in runtimes:
    for device in devices:
        try:
            result = subprocess.run(
                ["xcrun", "simctl", "create", name,
                 device["identifier"], runtime["identifier"]],
                capture_output=True, text=True, check=False, timeout=45
            )
        except subprocess.TimeoutExpired:
            print(f"::warning::Timed out creating {device['name']}", file=sys.stderr)
            continue
        if result.returncode == 0 and result.stdout.strip():
            print(f"::notice::Using {device['name']} on {runtime['identifier']}",
                  file=sys.stderr)
            print(result.stdout.strip())
            sys.exit(0)
        reason = " ".join(result.stderr.split())[:220]
        print(f"::warning::Rejected {device['name']} on {runtime['identifier']}: "
              f"{reason}", file=sys.stderr)
print(f"::error::No compatible {size}-inch iPad/runtime pair", file=sys.stderr)
sys.exit(67)
PY
}

# Use an app already compiled and XCTest-verified by Build ATHLTH.
# A manual/legacy run can still use its local build.
if [ -n "${ATHLTH_IPAD_SMOKE_APP:-}" ]; then
  APP="$ATHLTH_IPAD_SMOKE_APP"
else
  APP=$(find "$RUNNER_TEMP/DerivedData/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name 'ATHLTH.app' -print -quit)
fi
test -n "$APP"
test -d "$APP"
echo "Launching prebuilt simulator app: $APP"

# CI executes 11- and 13-inch layouts as independent jobs on fresh Macs.
# The legacy 'all' mode remains available for manual smoke runs.
IPAD_SIZE="${ATHLTH_IPAD_SMOKE_SIZE:-all}"
case "$IPAD_SIZE" in
  11|13|all) ;;
  *) echo "::error::Unsupported ATHLTH_IPAD_SMOKE_SIZE: $IPAD_SIZE"; exit 64 ;;
esac
CURRENT_SIZE="$IPAD_SIZE"
if [ "$CURRENT_SIZE" = "all" ]; then CURRENT_SIZE=11; fi
IPAD_SIMULATOR_OWNED=0
if UDID=$(select_registered_ipad "$CURRENT_SIZE"); then
  echo "::notice::Reusing registered ${CURRENT_SIZE}-inch iPad $UDID"
else
  UDID=$(create_compatible_ipad "$CURRENT_SIZE" "ATHLTH-iPad-${CURRENT_SIZE}")
  IPAD_SIMULATOR_OWNED=1
  echo "::notice::Created temporary ${CURRENT_SIZE}-inch iPad $UDID"
fi
cleanup() {
  # Only delete simulators that this test created.
  if [ "$IPAD_SIMULATOR_OWNED" = "1" ]; then
    simctl_bounded "shutdown temporary iPad" 35 shutdown "$UDID" >/dev/null 2>&1 || true
    simctl_bounded "delete temporary iPad" 35 delete "$UDID" >/dev/null 2>&1 || true
  else
    echo "::notice::Preserving pre-existing simulator $UDID"
  fi
}
trap cleanup EXIT
# An already booted registered simulator can report a nonzero boot status.
# Only a responsive launchctl probe is accepted below.
simctl_bounded "boot ${CURRENT_SIZE}-inch iPad" 100 boot "$UDID" || true
# Hosted Xcode 27 simulators sometimes finish booting after bootstatus -b
# itself stalls. Verify the device is genuinely Booted and its launch services
# respond before attempting installation; never treat a timeout alone as success.
wait_for_ipad_services() {
  local size="$1" attempt
  for attempt in 1 2 3; do
    # On hosted Xcode 27, bootstatus can stall while launchd already works.
    # Neither a Booted label nor a timeout alone is evidence of success.
    if simctl_bounded "probe already-responsive ${size}-inch iPad" 30 spawn "$UDID" launchctl list; then
      return 0
    fi
    if ! simctl_bounded "wait for ${size}-inch iPad boot (attempt ${attempt})" 150 bootstatus "$UDID" -b; then
      echo "::warning::bootstatus incomplete; probing launch services regardless."
    fi
    if simctl_bounded "probe ${size}-inch iPad launch services (attempt ${attempt})" 45 spawn "$UDID" launchctl list; then
      return 0
    fi
    echo "::warning::CoreSimulator not responsive after boot attempt ${attempt}; collecting diagnostics."
    {
      date -u
      simctl_bounded "diagnose booted simulators" 25 list devices booted || true
      simctl_bounded "diagnose available runtimes" 25 list runtimes || true
    } >> "$RUNNER_TEMP/athlth-ipad-diagnostics.txt" 2>&1 || true
    if [ "$attempt" -eq 3 ]; then
      echo "::error::iPad simulator failed to become responsive after three attempts."
      return 1
    fi
    simctl_bounded "shutdown ${size}-inch iPad after boot stall" 65 shutdown "$UDID" || true
    # A failed boot request is recoverable: the next iteration verifies services.
    simctl_bounded "restart ${size}-inch iPad after boot stall" 120 boot "$UDID" || \
      echo "::warning::CoreSimulator rejected restart; checking actual device state next."
  done
}
if ! wait_for_ipad_services "$CURRENT_SIZE"; then
  if [ "$IPAD_SIMULATOR_OWNED" = "1" ]; then
    echo "::error::Temporary iPad never became responsive; refusing to pass."
    exit 1
  fi
  echo "::warning::Registered simulator unresponsive; trying a fresh isolated device."
  UDID=$(create_compatible_ipad "$CURRENT_SIZE" "ATHLTH-iPad-fallback")
  IPAD_SIMULATOR_OWNED=1
  simctl_bounded "boot fresh fallback iPad" 100 boot "$UDID" || \
    echo "::warning::Fallback boot returned an error; verifying launch services."
  wait_for_ipad_services "$CURRENT_SIZE"
fi
# CoreSimulator on fresh hosted Macs sometimes reports boot complete while its
# installation service is still initializing. A single 180s timeout is not
# evidence of an app crash. Retry once after a bounded service restart, but
# never pass the smoke test without a real install, launch and screenshot.
install_ipad_app() {
  local size="$1"
  if simctl_bounded "install ATHLTH on ${size}-inch iPad (first attempt)" 240 install "$UDID" "$APP"; then
    return 0
  fi

  echo "::warning::CoreSimulator installation failed; collecting diagnostics before one retry."
  simctl_bounded "diagnose install device state" 30 list devices booted > "$RUNNER_TEMP/athlth-ipad-diagnostics.txt" 2>&1 || true
  simctl_bounded "diagnose install services" 40 spawn "$UDID" launchctl list >> "$RUNNER_TEMP/athlth-ipad-diagnostics.txt" 2>&1 || true
  # A hung install may leave installd unresponsive. Restart the simulator
  # instead of assuming that simply repeating install will make progress.
  simctl_bounded "shutdown ${size}-inch iPad before retry" 60 shutdown "$UDID" || true
  simctl_bounded "reboot ${size}-inch iPad before retry" 120 boot "$UDID" || \
    echo "::warning::Simulator reboot request failed; probing actual launch services."
  wait_for_ipad_services "$size"
  simctl_bounded "install ATHLTH on ${size}-inch iPad (final attempt)" 300 install "$UDID" "$APP"
}
install_ipad_app "$CURRENT_SIZE"

validate_screen() {
  local label="$1"
  local screenshot="$RUNNER_TEMP/athlth-ipad-$label.png"
  local entropy="0"

  # Fresh iPad simulators can continue rendering their launch
  # surface after simctl launch returns a PID. Do not mistake one
  # unfinished frame for an application-level rendering failure.
  # Still fail when every sample stays visually blank.
  for attempt in 1 2 3 4; do
    sleep 8
    # A screenshot service can hang after many successful preview launches.
    # Retry a capture only when the app and simulator remain responsive;
    # never convert a crash, blank frame, or unavailable simulator to success.
    if ! simctl_bounded "screenshot iPad $label (attempt $attempt)" 50 io "$UDID" screenshot "$screenshot"; then
      echo "::warning::Screenshot capture failed for $label; verifying app and simulator before retry."
      # Capture diagnostic evidence, but a transient launchctl probe failure
      # must not abort the bounded screenshot retry loop.
      simctl_bounded "diagnose screenshot device services" 30 spawn "$UDID" launchctl list \
        >> "$RUNNER_TEMP/athlth-ipad-diagnostics.txt" 2>&1 || true
      simctl_bounded "capture screenshot failure logs" 45 spawn "$UDID" log show --last 2m --style compact \
        --predicate 'process == "ATHLTH" OR eventMessage CONTAINS "com.wesc9.athlth"' \
        >> "$RUNNER_TEMP/athlth-ipad-diagnostics.txt" 2>&1 || true
      if [ "$attempt" -eq 4 ]; then
        echo "::error::iPad $label screenshot capture failed four times."
        return 1
      fi
      continue
    fi
    test -s "$screenshot"

    entropy=$(magick "$screenshot" -colorspace Gray -format "%[entropy]" info:)
    echo "iPad $label full-frame screenshot entropy (attempt $attempt): $entropy"
    if [ "$label" = "safe-startup" ]; then
      # The real recovery card occupies a small, centered area on iPad.
      # Full-frame entropy diluted its visible text and buttons below the
      # threshold on both 11- and 13-inch captures. Inspect the actual card,
      # excluding status bar and corner indicators; retain the same threshold
      # and independent PID-specific recovery appearance assertion below.
      entropy=$(magick "$screenshot" -gravity center -crop 60%x30%+0+0 +repage -colorspace Gray -format "%[entropy]" info:)
      echo "iPad $label content-region screenshot entropy (attempt $attempt): $entropy"
    fi

    if python3 - "$entropy" <<'PY'
import sys
raise SystemExit(0 if float(sys.argv[1]) >= 0.025 else 1)
PY
    then
      return 0
    fi
  done

  echo "::error::ATHLTH iPad $label stayed visually blank after four frames (entropy=$entropy)."
  # A live PID is not sufficient evidence that a SwiftUI surface
  # rendered. Capture simulator diagnostics when the image remains
  # blank; retain the PNG even on failure for visual inspection.
  simctl_bounded "capture rendering error logs" 65 spawn "$UDID" log show --last 3m --style compact \
    --predicate 'process == "ATHLTH" OR eventMessage CONTAINS "com.wesc9.athlth"' \
    2>&1 | tail -n 250 || true
  return 1
}

# Appearance evidence must outlive all four bounded screenshot attempts and
# diagnostic probes. Keep the same live PID, category, exact marker and visual
# assertions; a longer log window never substitutes for a successful screenshot.
# Verify real signed-out startup on both 11- and 13-inch iPads.
# Cold CoreSimulator launches can stall before returning a PID. As for tabs,
# retry only a timeout, after checking services, with all UI checks intact.
if LAUNCH_OUTPUT=$(simctl_bounded "launch iPad onboarding" 65 launch "$UDID" com.wesc9.athlth); then
  :
else
  launch_status=$?
  if [ "$launch_status" -ne 124 ]; then
    exit "$launch_status"
  fi
  simctl_bounded "probe services after onboarding timeout" 45 spawn "$UDID" launchctl list \
    >> "$RUNNER_TEMP/athlth-ipad-diagnostics.txt" 2>&1 || exit 124
  LAUNCH_OUTPUT=$(simctl_bounded "retry launch iPad onboarding" 90 launch --terminate-running-process "$UDID" com.wesc9.athlth)
fi
echo "$LAUNCH_OUTPUT"
LAUNCH_PID=$(echo "$LAUNCH_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
sleep 5
if [ -z "$LAUNCH_PID" ] || ! kill -0 "$LAUNCH_PID" 2>/dev/null; then
  echo "::error::ATHLTH iPad onboarding exited before rendering."
  exit 1
fi
validate_screen "onboarding"
if ! kill -0 "$LAUNCH_PID" 2>/dev/null; then
  echo "::error::ATHLTH iPad onboarding exited after rendering."
  exit 1
fi
simctl_verify_log "verify signed-out first screen" 65 spawn "$UDID" log show --last 15m --style compact \
  --predicate "processIdentifier == $LAUNCH_PID AND subsystem == \"com.wesc9.athlth\" AND category == \"Startup\"" > "$RUNNER_TEMP/athlth-ipad-onboarding.log"
grep -Fq "ATHLTH signed-out onboarding appeared" "$RUNNER_TEMP/athlth-ipad-onboarding.log" || { echo "::error::Missing onboarding appearance for PID $LAUNCH_PID"; cat "$RUNNER_TEMP/athlth-ipad-onboarding.log"; exit 1; }
simctl_bounded "terminate iPad onboarding" 35 terminate "$UDID" com.wesc9.athlth || true

# Exercise the production AppRootView and its real lifecycle modifier graph
# with offline preview data before the isolated tab smoke checks. This
# catches startup failures hidden by the compatibility-only root.
DATA_CONTAINER=$(simctl_bounded "locate iPad data container" 35 get_app_container "$UDID" com.wesc9.athlth data)
JOURNAL="$DATA_CONTAINER/Library/Application Support/athlth-studio-startup-journal.json"
LAST_PRODUCTION_PID=0
for ATTEMPT in 1 2 3; do
  PRODUCTION_OUTPUT=$(simctl_bounded "launch iPad production root $ATTEMPT" 65 launch --terminate-running-process "$UDID" com.wesc9.athlth \
    --athlth-compatibility-preview --athlth-ipad-production-root-smoke --athlth-compatibility-tab=0 2>&1)
  echo "$PRODUCTION_OUTPUT"
  PRODUCTION_PID=$(echo "$PRODUCTION_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
  test -n "$PRODUCTION_PID" && test "$PRODUCTION_PID" != "$LAST_PRODUCTION_PID"
  LAST_PRODUCTION_PID="$PRODUCTION_PID"
  sleep 12
  if ! kill -0 "$PRODUCTION_PID" 2>/dev/null; then
    echo "::error::ATHLTH iPad production root exited before rendering on attempt $ATTEMPT."
    exit 1
  fi
  if [ "$ATTEMPT" = 1 ]; then
    validate_screen "production-root"
  else
    validate_screen "production-root-$ATTEMPT"
  fi
  PRODUCTION_LOG="$RUNNER_TEMP/athlth-ipad-production-root-$ATTEMPT.log"
  # Screenshot transport retries can take more than three minutes.
  # Keep PID-specific evidence from the same live process in the window.
  simctl_verify_log "verify production Studio appearance" 65 spawn "$UDID" log show --last 15m --style compact \
    --predicate "processIdentifier == $PRODUCTION_PID AND subsystem == \"com.wesc9.athlth\" AND (category == \"iPadSmoke\" OR category == \"StudioSmoke\")" > "$PRODUCTION_LOG" 2>&1
  cat "$PRODUCTION_LOG"
  grep -Fq "ATHLTH production iPad Studio root appeared" "$PRODUCTION_LOG" || { echo "::error::Missing production Studio root appearance on attempt $ATTEMPT (PID $PRODUCTION_PID)."; exit 1; }
  grep -Fq "Studio destination appeared: overview" "$PRODUCTION_LOG" || { echo "::error::Missing Studio overview appearance on attempt $ATTEMPT (PID $PRODUCTION_PID)."; exit 1; }
  # The journal must be cleared by the actual stable-mount timer.
  python3 - "$JOURNAL" <<'PY'
import json, pathlib, sys
journal = pathlib.Path(sys.argv[1])
assert json.loads(journal.read_text())["incompleteLaunches"] == 0, "Studio did not reach the healthy launch checkpoint"
PY
  kill -0 "$PRODUCTION_PID"
  simctl_bounded "terminate iPad production root" 35 terminate "$UDID" com.wesc9.athlth || true
done

# Verify the actual on-disk journal (not a flag that bypasses recovery).
# Simulate two prior interrupted mounts without intentionally crashing or
# touching a real user's account, and assert that the next launch recovers.
python3 - "$APP/Info.plist" "$JOURNAL" <<'PY'
import json, pathlib, plistlib, sys
with open(sys.argv[1], "rb") as f:
    info = plistlib.load(f)
journal = pathlib.Path(sys.argv[2])
journal.parent.mkdir(parents=True, exist_ok=True)
build = f"{info['CFBundleShortVersionString']}-{info['CFBundleVersion']}"
journal.write_text(json.dumps({"build": build, "incompleteLaunches": 2}))
PY
RECOVERY_OUTPUT=$(simctl_bounded "launch iPad crash-loop recovery" 65 launch --terminate-running-process "$UDID" com.wesc9.athlth \
  --athlth-compatibility-preview --athlth-ipad-production-root-smoke --athlth-compatibility-tab=0 2>&1)
echo "$RECOVERY_OUTPUT"
RECOVERY_PID=$(echo "$RECOVERY_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
sleep 8
test -n "$RECOVERY_PID" && kill -0 "$RECOVERY_PID"
# Preserve process-specific journal and appearance evidence even if the
# screenshot service fails. A log alone must never pass this visual gate.
RECOVERY_VISUAL_STATUS=0
validate_screen "safe-startup" || RECOVERY_VISUAL_STATUS=$?
RECOVERY_LOG_STATUS=0
simctl_verify_log "verify recovery appearance" 65 spawn "$UDID" log show --last 15m --style compact \
  --predicate "processIdentifier == $RECOVERY_PID AND subsystem == \"com.wesc9.athlth\" AND category == \"Startup\"" > "$RUNNER_TEMP/athlth-ipad-recovery.log" 2>&1 || RECOVERY_LOG_STATUS=$?
cat "$RUNNER_TEMP/athlth-ipad-recovery.log"
kill -0 "$RECOVERY_PID"
test "$RECOVERY_LOG_STATUS" -eq 0
grep -Fq "Studio recovery appeared" "$RUNNER_TEMP/athlth-ipad-recovery.log"
test "$RECOVERY_VISUAL_STATUS" -eq 0
simctl_bounded "terminate iPad recovery" 35 terminate "$UDID" com.wesc9.athlth || true
rm -f "$JOURNAL"


# Test real Coach surfaces using local deterministic fixtures, without an AI
# request or any changes to real training data.
for FLOW in workout plan; do
  for STAGE in intake generating preview; do
    COACH_ARGS=(--athlth-compatibility-preview "--athlth-coach-stage=$STAGE")
    if [ "$FLOW" = "plan" ]; then COACH_ARGS+=(--athlth-coach-plan); fi
    COACH_OUTPUT=$(simctl_bounded "launch iPad Coach $FLOW $STAGE" 65 launch --terminate-running-process "$UDID" com.wesc9.athlth "${COACH_ARGS[@]}" 2>&1) || {
      # The output is captured, so a stalled launch was silent. Show it, and what kept the Mac busy.
      result=$?
      echo "$COACH_OUTPUT"
      ps -Ao pcpu,pid,etime,comm -r | head -n 20
      exit "$result"
    }
    echo "$COACH_OUTPUT"
    COACH_PID=$(echo "$COACH_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
    sleep 5
    test -n "$COACH_PID" && kill -0 "$COACH_PID"
    validate_screen "coach-$FLOW-$STAGE"
    kill -0 "$COACH_PID"
    simctl_verify_log "verify Coach $FLOW $STAGE appearance" 65 spawn "$UDID" log show --last 15m --style compact --predicate "processIdentifier == $COACH_PID AND subsystem == \"com.wesc9.athlth\" AND category == \"CoachSmoke\"" > "$RUNNER_TEMP/athlth-coach-$FLOW-$STAGE.log"
    grep -Fq "Coach stage appeared: $STAGE" "$RUNNER_TEMP/athlth-coach-$FLOW-$STAGE.log" || { echo "::error::Missing Coach $FLOW $STAGE appearance for PID $COACH_PID"; cat "$RUNNER_TEMP/athlth-coach-$FLOW-$STAGE.log"; exit 1; }
    kill -0 "$COACH_PID"
    simctl_bounded "terminate iPad Coach" 35 terminate "$UDID" com.wesc9.athlth || true
  done
done

# Cover all nine native destinations on each screen size. The marker must
# come from the selected detail view, not the sidebar or a launch screen.
for DESTINATION in overview train planner insights history explore community coach settings; do
  DEST_OUTPUT=$(simctl_bounded "launch iPad Studio $DESTINATION" 65 launch --terminate-running-process "$UDID" com.wesc9.athlth \
    --athlth-compatibility-preview "--athlth-compatibility-studio-destination=$DESTINATION" 2>&1)
  echo "$DEST_OUTPUT"
  DEST_PID=$(echo "$DEST_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
  sleep 5
  test -n "$DEST_PID" && kill -0 "$DEST_PID"
  validate_screen "studio-$DESTINATION"
  kill -0 "$DEST_PID"
  simctl_verify_log "verify Studio $DESTINATION" 65 spawn "$UDID" log show --last 15m --style compact \
    --predicate "processIdentifier == $DEST_PID AND subsystem == \"com.wesc9.athlth\" AND category == \"StudioSmoke\"" > "$RUNNER_TEMP/athlth-ipad-studio-$DESTINATION.log"
  grep -Fq "Studio destination appeared: $DESTINATION" "$RUNNER_TEMP/athlth-ipad-studio-$DESTINATION.log" || { echo "::error::Missing Studio $DESTINATION appearance for PID $DEST_PID"; cat "$RUNNER_TEMP/athlth-ipad-studio-$DESTINATION.log"; exit 1; }
  kill -0 "$DEST_PID"
  simctl_bounded "terminate Studio $DESTINATION" 35 terminate "$UDID" com.wesc9.athlth || true
done

if [ "$IPAD_SIZE" = "13" ]; then
  # A separate runner with the real 13-inch layout must exercise the
  # Studio destinations most vulnerable to environment and split-view
  # regressions, not just a single Home frame.
  preview_13_inch() {
    local label="$1"
    local argument="$2"
    local output
    local pid

    output=$(simctl_bounded "launch 13-inch $label" 65 launch "$UDID" com.wesc9.athlth \
      --athlth-compatibility-preview "$argument" 2>&1)
    echo "$output"
    pid=$(echo "$output" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
    sleep 5
    if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
      echo "::error::ATHLTH 13-inch $label exited before rendering."
      return 1
    fi
    validate_screen "13-inch-$label"
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "::error::ATHLTH 13-inch $label crashed after rendering."
      return 1
    fi
    simctl_bounded "terminate 13-inch preview" 35 terminate "$UDID" com.wesc9.athlth || true
  }

  preview_13_inch "home" "--athlth-compatibility-tab=0"
  preview_13_inch "train-today" "--athlth-compatibility-train-today"
  preview_13_inch "plan-studio" "--athlth-compatibility-tab=1"
  preview_13_inch "explore" "--athlth-compatibility-tab=3"
  preview_13_inch "workout-planner" "--athlth-compatibility-workout-planner"
  preview_13_inch "library-exercises" "--athlth-compatibility-library=exercises"
  preview_13_inch "profile" "--athlth-compatibility-sidebar=profile"
  echo "ATHLTH 13-inch iPad Home, Plan Studio, library, and Profile passed."
  exit 0
fi


for TAB in 0 1 2 3 4; do
  echo "Rendering ATHLTH iPad tab $TAB"

  # A hosted CoreSimulator can stall on a launch request even while the
  # installed app and its launch services remain healthy. Preserve the first
  # error and retry only a simulator timeout, never a real launch failure.
  if TAB_OUTPUT=$(simctl_bounded "launch iPad tab $TAB" 65 launch "$UDID" com.wesc9.athlth \
    --athlth-compatibility-preview \
    "--athlth-compatibility-tab=$TAB" 2>&1); then
    echo "$TAB_OUTPUT"
  else
    launch_status=$?
    echo "$TAB_OUTPUT" >&2
    if [ "$launch_status" -ne 124 ]; then
      echo "::error::iPad tab $TAB launch failed with status $launch_status"
      exit "$launch_status"
    fi
    echo "::warning::CoreSimulator launch timed out on tab $TAB; checking services before one retry."
    simctl_bounded "probe iPad services after tab timeout" 45 spawn "$UDID" launchctl list \
      >> "$RUNNER_TEMP/athlth-ipad-diagnostics.txt" 2>&1 || {
        echo "::error::iPad simulator services unavailable after tab $TAB timeout."
        exit 124
      }
    # The first request may have launched the app despite its timed-out reply.
    simctl_bounded "terminate timed-out tab preview" 35 terminate "$UDID" com.wesc9.athlth \
      >> "$RUNNER_TEMP/athlth-ipad-diagnostics.txt" 2>&1 || true
    if TAB_OUTPUT=$(simctl_bounded "retry launch iPad tab $TAB" 90 launch "$UDID" com.wesc9.athlth \
      --athlth-compatibility-preview \
      "--athlth-compatibility-tab=$TAB" 2>&1); then
      echo "$TAB_OUTPUT"
    else
      launch_status=$?
      echo "$TAB_OUTPUT" >&2
      echo "::error::iPad tab $TAB still failed after bounded simulator recovery (status $launch_status)."
      exit "$launch_status"
    fi
  fi

  TAB_PID=$(echo "$TAB_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
  sleep 5

  if [ -z "$TAB_PID" ] || ! kill -0 "$TAB_PID" 2>/dev/null; then
    echo "::error::ATHLTH iPad tab $TAB exited after launch."
    simctl_bounded "capture iPad crash logs" 65 spawn "$UDID" log show --last 3m --style compact --predicate 'process == "ATHLTH" OR eventMessage CONTAINS "com.wesc9.athlth"' || true
    exit 1
  fi

  validate_screen "tab-$TAB"
  kill -0 "$TAB_PID"
  simctl_bounded "terminate iPad preview" 35 terminate "$UDID" com.wesc9.athlth || true
done

# Exercise the real shared Train workspace, not merely the Studio tabs.
TRAIN_OUTPUT=$(simctl_bounded "launch iPad Train Today" 65 launch "$UDID" com.wesc9.athlth \
  --athlth-compatibility-preview --athlth-compatibility-train-today 2>&1)
echo "$TRAIN_OUTPUT"
TRAIN_PID=$(echo "$TRAIN_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
sleep 5
if [ -z "$TRAIN_PID" ] || ! kill -0 "$TRAIN_PID" 2>/dev/null; then
  echo "::error::ATHLTH iPad Train Today exited before rendering."
  exit 1
fi
validate_screen "train-today"
if ! kill -0 "$TRAIN_PID" 2>/dev/null; then
  echo "::error::ATHLTH iPad Train Today crashed after rendering."
  exit 1
fi
simctl_bounded "terminate iPad Train preview" 35 terminate "$UDID" com.wesc9.athlth || true

# Verify the new native Studio library pages on the iPad, not
# just the five top-level tabs. A missing source/empty layout must
# no longer be hidden behind the full-screen Train overlay.
for LIBRARY in overview exercises workouts trainingPlans routes; do
  echo "Rendering inline ATHLTH iPad library: $LIBRARY"

  LIBRARY_OUTPUT=$(simctl_bounded "launch iPad library $LIBRARY" 65 launch "$UDID" com.wesc9.athlth \
    --athlth-compatibility-preview \
    "--athlth-compatibility-library=$LIBRARY" 2>&1)
  echo "$LIBRARY_OUTPUT"

  LIBRARY_PID=$(echo "$LIBRARY_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
  sleep 5

  if [ -z "$LIBRARY_PID" ] || ! kill -0 "$LIBRARY_PID" 2>/dev/null; then
    echo "::error::ATHLTH iPad library $LIBRARY exited after launch."
    simctl_bounded "capture iPad crash logs" 65 spawn "$UDID" log show --last 3m --style compact --predicate 'process == "ATHLTH"' || true
    exit 1
  fi

  validate_screen "library-$LIBRARY"
  kill -0 "$LIBRARY_PID"
  simctl_bounded "terminate iPad preview" 35 terminate "$UDID" com.wesc9.athlth || true
done

# Profile previously crashed with SwiftUI EnvironmentObject.error()
# when selected from the real iPad sidebar. Verify it stays alive.
PROFILE_OUTPUT=$(simctl_bounded "launch iPad profile" 65 launch "$UDID" com.wesc9.athlth \
  --athlth-compatibility-preview \
  "--athlth-compatibility-sidebar=profile" 2>&1)
echo "$PROFILE_OUTPUT"
PROFILE_PID=$(echo "$PROFILE_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
sleep 5
if [ -z "$PROFILE_PID" ] || ! kill -0 "$PROFILE_PID" 2>/dev/null; then
  echo "::error::ATHLTH iPad sidebar Profile crashed during presentation."
  simctl_bounded "capture iPad profile crash logs" 65 spawn "$UDID" log show --last 3m --style compact --predicate 'process == "ATHLTH"' || true
  exit 1
fi
validate_screen "sidebar-profile"
if ! kill -0 "$PROFILE_PID" 2>/dev/null; then
  echo "::error::ATHLTH iPad sidebar Profile crashed after rendering."
  exit 1
fi
simctl_bounded "terminate iPad preview" 35 terminate "$UDID" com.wesc9.athlth || true

# A real focused-day workout planner was previously skipped by every
# iPad simulator check. Launch the exact editorial-dashboard planning flow,
# not merely the Plan Studio landing page; keep a screenshot artifact and
# fail if its SwiftUI view tree crashes while the new grid is rendered.
PLANNER_OUTPUT=$(simctl_bounded "launch iPad premium workout planner" 65 launch "$UDID" com.wesc9.athlth \
  --athlth-compatibility-preview \
  --athlth-compatibility-workout-planner 2>&1)
echo "$PLANNER_OUTPUT"
PLANNER_PID=$(echo "$PLANNER_OUTPUT" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')
sleep 5
if [ -z "$PLANNER_PID" ] || ! kill -0 "$PLANNER_PID" 2>/dev/null; then
  echo "::error::ATHLTH iPad workout planner exited before rendering."
  exit 1
fi
validate_screen "premium-workout-planner"
if ! kill -0 "$PLANNER_PID" 2>/dev/null; then
  echo "::error::ATHLTH iPad workout planner crashed after rendering."
  exit 1
fi
simctl_bounded "terminate iPad planner preview" 35 terminate "$UDID" com.wesc9.athlth || true

# The 11-inch matrix includes the focused planner; 13-inch tests its
# larger editor layout independently on a fresh runner.
if [ "$IPAD_SIZE" = "11" ]; then
  echo "ATHLTH 11-inch iPad onboarding, tabs, libraries and profile passed."
  exit 0
fi

# Check the actual first logged-in Studio frame on a larger iPad,
# in addition to the 11-inch device tested above. Keep the PNG for
# visual inspection; entropy alone cannot prove layout quality.
if UDID_13=$(create_compatible_ipad 13 "ATHLTH-iPad-13"); then
  echo "Rendering the first Studio screen on a 13-inch iPad."
  if [ "$IPAD_SIMULATOR_OWNED" = "1" ]; then
    simctl_bounded "shutdown previous temporary iPad" 35 shutdown "$UDID" >/dev/null 2>&1 || true
    simctl_bounded "delete previous temporary iPad" 35 delete "$UDID" >/dev/null 2>&1 || true
  fi
  UDID="$UDID_13"
  IPAD_SIMULATOR_OWNED=1
  simctl_bounded "boot 13-inch iPad" 100 boot "$UDID" || \
    echo "::warning::13-inch boot request failed; checking simulator readiness."
  wait_for_ipad_services 13
  install_ipad_app 13
  simctl_bounded "launch 13-inch iPad home" 65 launch "$UDID" com.wesc9.athlth \
    --athlth-compatibility-preview \
    "--athlth-compatibility-tab=0"
  validate_screen "13-inch-home"
  simctl_bounded "terminate iPad preview" 35 terminate "$UDID" com.wesc9.athlth || true
else
  code=$?
  if [ "$code" -eq 66 ]; then
    echo "::warning::No 13-inch iPad simulator type available; 11-inch tested."
  else
    echo "::error::13-inch iPad simulator setup failed (exit $code)"
    exit "$code"
  fi
fi

echo "ATHLTH onboarding, five tabs, five inline library pages and 13-inch Home checked for blank frames."
