#!/usr/bin/env bash
# Pictures of the Watch home pages from the Debug build, for looking at.
# Informational only: this never decides whether a build is good.
set -euo pipefail
out="${1:?output folder}"
mkdir -p "$out"
app=$(find build -name ATHLTH.app -path '*watchsimulator*' -maxdepth 4 | head -1)
test -d "$app"
id=com.wesc9.athlth.watchkitapp

for size in 46mm 40mm; do
  device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
for runtime, devices in sorted(json.load(sys.stdin)["devices"].items(), reverse=True):
    if "watchOS" in runtime:
        for device in devices:
            if sys.argv[1] in device["name"]:
                print(device["udid"]); raise SystemExit
' "$size")
  if [ -z "$device" ]; then echo "No $size simulator"; continue; fi
  xcrun simctl boot "$device" || true
  xcrun simctl bootstatus "$device" -b
  xcrun simctl install "$device" "$app"
  for page in today start workouts; do
    xcrun simctl launch --terminate-running-process "$device" "$id" \
      -athlth.debug.watchHomePage "$page" -athlth.appearance.theme midnightNavy \
      -settings.language nb -AppleLanguages '(nb)' -AppleLocale nb_NO
    sleep 12
    xcrun simctl io "$device" screenshot "$out/$size-$page.png"
  done
  xcrun simctl shutdown "$device" || true
done
