#!/bin/bash
# Photographs the real app with invented example content for the App Store.
# usage: capture_store_screenshots.sh <ios|watch> <path to .app> <output folder>
set -euo pipefail
PLATFORM="$1"; APP="$2"; OUT="$3"
mkdir -p "$OUT"
BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")

# Newest installed runtime that has one of the wanted models.
pick() {
  xcrun simctl list devices available -j | python3 -c '
import json, re, sys
kind, names = sys.argv[1], sys.argv[2:]
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    match = re.search(r"SimRuntime\." + kind + r"-(\d+)-(\d+)", runtime)
    if not match: continue
    for device in devices:
        for rank, name in enumerate(names):
            if name in device["name"]:
                found.append(((int(match[1]), int(match[2])), -rank, device["udid"], device["name"]))
found.sort(reverse=True)
if found: print(found[0][2] + "|" + found[0][3])
' "$@"
}

photograph() { # udid, file, language, locale, extra arguments
  local udid="$1" file="$2" language="$3" locale="$4"; shift 4
  xcrun simctl terminate "$udid" "$BUNDLE" >/dev/null 2>&1 || true
  SIMCTL_CHILD_TZ=Europe/Oslo xcrun simctl launch "$udid" "$BUNDLE" \
    --athlth-compatibility-preview --athlth-store-demo "$@" \
    -AppleLanguages "($language)" -AppleLocale "$locale"
  sleep "${SETTLE:-40}"
  xcrun simctl io "$udid" screenshot --type=png "$OUT/$file.png"
  sips -g pixelWidth -g pixelHeight "$OUT/$file.png" | tail -2
}

run() { # label, udid|name, kinds of picture
  local label="$1" udid="${2%%|*}" name="${2#*|}"
  echo "::notice::$label pictures on $name"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b
  if [ "$label" != watch ]; then
    xcrun simctl ui "$udid" appearance light || true
    xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiMode active \
      --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
  fi
  xcrun simctl install "$udid" "$APP"
  # The first launch is slow; it is thrown away.
  photograph "$udid" "warmup" nb nb_NO --athlth-compatibility-tab=0 || true
  rm -f "$OUT/warmup.png"
  local pair language locale
  for pair in nb:nb_NO en:en_US; do
    language="${pair%%:*}"; locale="${pair#*:}"
    photograph "$udid" "$label-home-$language" "$language" "$locale" --athlth-compatibility-tab=0
    if [ "$label" = iphone ]; then
      photograph "$udid" "$label-feed-$language" "$language" "$locale" --athlth-compatibility-tab=0 --athlth-store-demo-feed
    fi
  done
  xcrun simctl shutdown "$udid" || true
}

if [ "$PLATFORM" = watch ]; then
  WATCH=$(pick watchOS "Series 11 (46mm)" "Series 10 (46mm)" "46mm" "Ultra 3")
  test -n "$WATCH"
  run watch "$WATCH"
else
  PHONE=$(pick iOS "iPhone 17 Pro Max" "iPhone 16 Pro Max" "Pro Max")
  PAD=$(pick iOS "iPad Pro 13-inch" "iPad Pro (12.9" "iPad Air 13-inch")
  test -n "$PHONE"; test -n "$PAD"
  run iphone "$PHONE"
  run ipad "$PAD"
fi
