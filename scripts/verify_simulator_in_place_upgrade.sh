#!/usr/bin/env bash
# Run only on a newly created, disposable simulator with two verified .app bundles.
# No TestFlight signing, no account credentials, no uninstall between builds.
set -euo pipefail
if [[ "$#" != 3 || "${ATHLTH_DISPOSABLE_SIMULATOR:-}" != 1 ]]; then
  echo "Usage: ATHLTH_DISPOSABLE_SIMULATOR=1 bash $0 UDID BUILD154.app BUILD155.app" >&2
  exit 64
fi
UDID="$1"
OLD="$2"
NEW="$3"
BUNDLE=com.wesc9.athlth
OUT="${RUNNER_TEMP:-/tmp}/athlth-upgrade-evidence"
mkdir -p "$OUT"
python3 - "$OLD/Info.plist" "$NEW/Info.plist" <<'PY'
import plistlib, sys
for path, version, build in zip(sys.argv[1:], ("3.1.4", "3.1.5"), ("154", "155")):
    with open(path, "rb") as f:
        info = plistlib.load(f)
    assert info["CFBundleIdentifier"] == "com.wesc9.athlth"
    assert info["CFBundleShortVersionString"] == version, info["CFBundleShortVersionString"]
    assert str(info["CFBundleVersion"]) == build, info["CFBundleVersion"]
    assert "iPhoneSimulator" in info["CFBundleSupportedPlatforms"]
PY
sim() {
  python3 - "$@" <<'PY'
import subprocess, sys
subprocess.run(["xcrun", "simctl", *sys.argv[1:]], check=True, timeout=120)
PY
}
# Require a clean simulator. Never erase or replace an existing user's container.
if sim get_app_container "$UDID" "$BUNDLE" data >/dev/null 2>&1; then
  echo "Refusing upgrade test: simulator already contains ATHLTH." >&2
  exit 1
fi
sim install "$UDID" "$OLD"
before="$(sim get_app_container "$UDID" "$BUNDLE" data)"
test -d "$before"
# First boot the actual previous app, then persist an independent sandbox
# sentinel. Model regression tests cover the account data schema separately.
old_pid="$(sim launch "$UDID" "$BUNDLE" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')"
sleep 8
test -n "$old_pid"
kill -0 "$old_pid"
sim terminate "$UDID" "$BUNDLE"
marker="$before/Library/Application Support/athlth-upgrade-sentinel"
mkdir -p "$(dirname "$marker")"
uuidgen > "$marker"
cp "$marker" "$OUT/sentinel-before.txt"

# Installing over the existing app is essential. Do not uninstall.
sim install "$UDID" "$NEW"
after="$(sim get_app_container "$UDID" "$BUNDLE" data)"
test -d "$after"
cmp "$OUT/sentinel-before.txt" "$after/Library/Application Support/athlth-upgrade-sentinel"
printf '%s\n%s\n' "$before" "$after" > "$OUT/data-container-paths.txt"

for ATTEMPT in 1 2 3; do
  pid="$(sim launch --terminate-running-process "$UDID" "$BUNDLE" | awk -F': ' '/com\.wesc9\.athlth:/ {print $2}')"
  test -n "$pid"
  sleep 12
  kill -0 "$pid"
  sim io "$UDID" screenshot "$OUT/upgrade-launch-$ATTEMPT.png"
  sim spawn "$UDID" log show --last 3m --style compact \
    --predicate "processIdentifier == $pid AND subsystem == \"com.wesc9.athlth\" AND category == \"Startup\"" \
    > "$OUT/upgrade-launch-$ATTEMPT.log"
  grep -Fq "ATHLTH signed-out onboarding appeared" "$OUT/upgrade-launch-$ATTEMPT.log"
  cmp "$OUT/sentinel-before.txt" "$after/Library/Application Support/athlth-upgrade-sentinel"
  kill -0 "$pid"
  sim terminate "$UDID" "$BUNDLE"
done
echo "Verified actual in-place simulator installation and three signed-out cold launches."
echo "This does not establish signed-in account migration or physical Watch behavior."
