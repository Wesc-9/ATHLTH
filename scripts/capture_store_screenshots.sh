#!/bin/bash
# Photographs the real app with invented example content for the App Store.
# usage: capture_store_screenshots.sh <ios|watch> <path to .app> <output folder>
set -euo pipefail
PLATFORM="$1"; APP="$2"; OUT="$3"
mkdir -p "$OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
# The title steers the round. It is read once, because every save makes a new commit.
TITLE=$(git -C "$HERE" log -1 --pretty=%s)
titled() { [[ "$TITLE" == *"[$1]"* ]]; }

# The simulator tools can hang forever. No command may stop the whole job.
bounded() { perl -e 'alarm shift; exec @ARGV' "$@"; }

# Finished pictures are saved at once, so a later failure cannot lose them.
save() {
  [ "${GITHUB_REF_NAME:-}" = store-screenshots ] || return 0
  bash "$HERE/save_store_screenshots.sh" "$1" || echo "::warning::Could not save $1"
}
echo "Languages in the app: $(cd "$APP" && ls -d ./*.lproj | tr "\n" " ")"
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
  bounded 60 xcrun simctl terminate "$udid" "$BUNDLE" >/dev/null 2>&1 || true
  SIMCTL_CHILD_TZ=Europe/Oslo bounded 240 xcrun simctl launch "$udid" "$BUNDLE" \
    --athlth-compatibility-preview --athlth-store-demo "$@" \
    -AppleLanguages "($language)" -AppleLocale "$locale" -settings.language "$language"
  sleep "${SETTLE:-40}"
  bounded 120 xcrun simctl io "$udid" screenshot --type=png "$OUT/$file.png"
  # An empty page is a tiny file: the app has not drawn anything yet.
  local again smallest="${SMALLEST:-150000}"
  for again in 1 2 3 4 5; do
    [ "$(stat -f%z "$OUT/$file.png" 2>/dev/null || echo 0)" -lt "$smallest" ] || break
    echo "::notice::$file is empty, waiting ($again). Running: $(bounded 30 xcrun simctl spawn "$udid" launchctl list 2>/dev/null | grep -F "$BUNDLE" || echo no)"
    sleep 45
    bounded 120 xcrun simctl io "$udid" screenshot --type=png "$OUT/$file.png" || true
  done
  if [ "$(stat -f%z "$OUT/$file.png" 2>/dev/null || echo 0)" -lt "$smallest" ]; then
    echo "::warning::$file stayed empty"
    find ~/Library/Logs/DiagnosticReports -name 'ATHLTH*' -mmin -20 -exec head -c 6000 {} \; 2>/dev/null || true
  fi
  sips -g pixelWidth -g pixelHeight "$OUT/$file.png" | tail -2
}

# Records one real screen. The page is given time to load before it moves.
film() { # udid, file, language, locale, seconds, times faster, extra arguments
  local udid="$1" file="$2" language="$3" locale="$4" seconds="$5" faster="$6"; shift 6
  bounded 60 xcrun simctl terminate "$udid" "$BUNDLE" >/dev/null 2>&1 || true
  SIMCTL_CHILD_TZ=Europe/Oslo bounded 240 xcrun simctl launch "$udid" "$BUNDLE" \
    --athlth-compatibility-preview --athlth-store-demo "$@" \
    -AppleLanguages "($language)" -AppleLocale "$locale" -settings.language "$language"
  sleep 13
  local raw="${RUNNER_TEMP:-/tmp}/$file.mov"
  rm -f "$raw"
  local log="$raw.log"
  xcrun simctl io "$udid" recordVideo --codec=h264 --force "$raw" > "$log" 2>&1 &
  local recorder=$! wait_for
  for wait_for in $(seq 1 60); do grep -q "Recording started" "$log" && break; sleep 0.5; done
  sleep "$seconds"
  kill -INT "$recorder" || true
  for wait_for in $(seq 1 45); do kill -0 "$recorder" 2>/dev/null || break; sleep 1; done
  if kill -0 "$recorder" 2>/dev/null; then
    echo "::warning::The recording of $file did not stop and was ended."
    kill -KILL "$recorder" || true
  fi
  wait "$recorder" || true
  [ -s "$raw" ] || { echo "::warning::No recording of $file"; return 1; }
  ffmpeg -nostdin -loglevel error -y -i "$raw" -an -vf "setpts=(PTS-STARTPTS)/$faster,fps=60,scale=886:-2:flags=lanczos,crop=886:1920:0:0" \
    -c:v libx264 -preset slow -crf 18 -pix_fmt yuv420p "$OUT/$file.mp4"
  ls -l "$OUT/$file.mp4"
  save "$file"
}

# More real screens for the App Store pictures.
stills() { # udid
  local pair language locale
  for pair in ${STILL_LANGUAGES:-nb:nb_NO en:en_US}; do
    language="${pair%%:*}"; locale="${pair#*:}"
    speak "$1" iphone "$language" "$locale"
    photograph "$1" "shot-welcome-$language" "$language" "$locale" --athlth-store-scene=welcome || true
    photograph "$1" "plan-ready-$language" "$language" "$locale" --athlth-store-scene=plan --athlth-store-plan=ready || true
    photograph "$1" "shot-strength-$language" "$language" "$locale" --athlth-store-scene=strength || true
    photograph "$1" "shot-ghost-$language" "$language" "$locale" --athlth-store-scene=ghost --athlth-store-lead || true
    photograph "$1" "shot-run-$language" "$language" "$locale" --athlth-store-scene=run || true
    photograph "$1" "shot-library-$language" "$language" "$locale" --athlth-store-scene=library --athlth-store-muscle=Chest || true
    photograph "$1" "shot-exercise-$language" "$language" "$locale" --athlth-store-scene=exercise || true
    save "strength, running and the library"
    photograph "$1" "shot-explore-$language" "$language" "$locale" --athlth-compatibility-tab=3 || true
    photograph "$1" "shot-insights-$language" "$language" "$locale" --athlth-compatibility-tab=2 || true
    photograph "$1" "shot-profile-$language" "$language" "$locale" --athlth-compatibility-tab=4 || true
    photograph "$1" "shot-compete-$language" "$language" "$locale" --athlth-store-scene=compete || true
    photograph "$1" "shot-share-$language" "$language" "$locale" --athlth-store-scene=share || true
    save "Explore, Insights, profile, competition and sharing"
  done
}

films() { # udid
  local pair language locale page
  # Scrolling is filmed ten times slower than in the finished clip, so a hitch
  # in the simulator is shorter than one picture and cannot be seen.
  # English is added when the Norwegian video is approved.
  for pair in ${FILM_LANGUAGES:-nb:nb_NO}; do
    language="${pair%%:*}"; locale="${pair#*:}"
    speak "$1" iphone "$language" "$locale"
    # The finished plan comes first: the other pages leave an unfinished draft.
    for page in ready goal chosen basics week; do
      photograph "$1" "plan-$page-$language" "$language" "$locale" --athlth-store-scene=plan "--athlth-store-plan=$page" || true
    done
    save "the plan pages"
    film "$1" "video-home-$language" "$language" "$locale" 80 10 --athlth-compatibility-tab=0 --athlth-store-scroll=900 || true
    film "$1" "video-library-$language" "$language" "$locale" 80 10 --athlth-store-scene=library --athlth-store-muscle=Chest --athlth-store-scroll=1300 || true
    film "$1" "video-ghost-$language" "$language" "$locale" 66 10 --athlth-store-scene=ghost || true
    film "$1" "video-profile-$language" "$language" "$locale" 80 10 --athlth-compatibility-tab=4 --athlth-store-scroll=800 || true
    film "$1" "video-insights-$language" "$language" "$locale" 80 10 --athlth-compatibility-tab=2 --athlth-store-scroll=1000 || true
    film "$1" "video-share-$language" "$language" "$locale" 24 1 --athlth-store-scene=share || true
  done
}

# The real start of the app for someone who is signed out: no example content.
# First single moments of the opening, then the whole start as a film.
opening() { # udid, label
  local udid="$1" label="$2" moment file raw log recorder wait_for seconds
  local moments=(-0.5 -0.2 0.2 0.55 1.3 1.5 1.8 2.1 3) films=("opening-$label-1" "opening-$label-2" "start-$label")
  # [big start] in the title: the big iPhone gets only the film of the start when signed in.
  if titled "big start" && [ "$label" = big ]; then moments=(); films=("start-$label"); fi
  for moment in ${moments[@]+"${moments[@]}"}; do
    file="opening-$label-$moment"
    bounded 60 xcrun simctl terminate "$udid" "$BUNDLE" >/dev/null 2>&1 || true
    bounded 240 xcrun simctl launch "$udid" "$BUNDLE" "--athlth-intro-time=$moment" \
      -AppleLanguages "(nb)" -AppleLocale nb_NO -settings.language nb || true
    sleep 14
    bounded 120 xcrun simctl io "$udid" screenshot --type=png "$OUT/$file.png" || true
  done
  [ "${#moments[@]}" -eq 0 ] || save "opening $label, single moments"
  # The first film is thrown away: the first start after an install is slow.
  # The last one is the start for someone who is signed in.
  for file in "${films[@]}"; do
    local kind=()
    seconds=14
    if [ "$file" = "start-$label" ]; then
      kind=(--athlth-compatibility-preview --athlth-store-demo --athlth-iphone-production-root-smoke)
      seconds=50 # Home takes long to draw in the simulator.
    fi
    bounded 60 xcrun simctl terminate "$udid" "$BUNDLE" >/dev/null 2>&1 || true
    raw="${RUNNER_TEMP:-/tmp}/$file.mov"; log="$raw.log"; rm -f "$raw"
    xcrun simctl io "$udid" recordVideo --codec=h264 --force "$raw" > "$log" 2>&1 &
    recorder=$!
    for wait_for in $(seq 1 60); do grep -q "Recording started" "$log" && break; sleep 0.5; done
    bounded 240 xcrun simctl launch "$udid" "$BUNDLE" ${kind[@]+"${kind[@]}"} \
      -AppleLanguages "(nb)" -AppleLocale nb_NO -settings.language nb || true
    sleep "$seconds"
    kill -INT "$recorder" || true
    for wait_for in $(seq 1 45); do kill -0 "$recorder" 2>/dev/null || break; sleep 1; done
    kill -KILL "$recorder" 2>/dev/null || true
    wait "$recorder" || true
    ffmpeg -nostdin -loglevel error -y -i "$raw" -an -vf "fps=60,scale=886:-2:flags=lanczos" \
      -c:v libx264 -preset slow -crf 18 -pix_fmt yuv420p "$OUT/$file.mp4" || true
  done
  save "opening $label, film"
}

# The whole device follows the language, so menus and the clock match the app.
speak() { # udid, label, language, locale
  local udid="$1" label="$2" language="$3" locale="$4" attempt
  bounded 90 xcrun simctl spawn "$udid" defaults write -g AppleLanguages -array "$language" || true
  bounded 90 xcrun simctl spawn "$udid" defaults write -g AppleLocale "$locale" || true
  bounded 180 xcrun simctl shutdown "$udid" || true
  bounded 300 xcrun simctl boot "$udid" || true
  bounded 600 xcrun simctl bootstatus "$udid" -b > /dev/null || true
  [ "$label" = watch ] && return 0
  # The first start after a reboot is slow, so that picture is thrown away.
  SETTLE=60 photograph "$udid" warmup "$language" "$locale" --athlth-compatibility-tab=0 || true
  rm -f "$OUT/warmup.png"
  for attempt in 1 2 3; do
    bounded 240 xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiMode active \
      --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100 && return 0
    echo "::notice::The clock was not set in attempt $attempt."
  done
}

run() { # label, udid|name, kinds of picture
  local label="$1" udid="${2%%|*}" name="${2#*|}"
  echo "::notice::$label pictures on $name"
  bounded 300 xcrun simctl boot "$udid" 2>/dev/null || true
  bounded 600 xcrun simctl bootstatus "$udid" -b > /dev/null || true
  bounded 900 xcrun simctl install "$udid" "$APP"
  bounded 60 xcrun simctl privacy "$udid" grant location "$BUNDLE" || true
  bounded 60 xcrun simctl location "$udid" set 59.9105,10.6846 || true
  # The first launch is slow; it is thrown away.
  photograph "$udid" "warmup" nb nb_NO --athlth-compatibility-tab=0 || true
  rm -f "$OUT/warmup.png"
  local pair language locale
  for pair in nb:nb_NO en:en_US; do
    language="${pair%%:*}"; locale="${pair#*:}"
    speak "$udid" "$label" "$language" "$locale"
    photograph "$udid" "$label-home-$language" "$language" "$locale" --athlth-compatibility-tab=0
    if [ "$label" = ipad ]; then
      photograph "$udid" "$label-welcome-$language" "$language" "$locale" --athlth-store-scene=welcome || true
      photograph "$udid" "$label-plan-$language" "$language" "$locale" --athlth-compatibility-tab=1 || true
      photograph "$udid" "$label-insights-$language" "$language" "$locale" --athlth-compatibility-tab=2 || true
      photograph "$udid" "$label-explore-$language" "$language" "$locale" --athlth-compatibility-tab=3 || true
      photograph "$udid" "$label-library-$language" "$language" "$locale" --athlth-compatibility-library=exercises || true
    fi
    if [ "$label" = iphone ]; then
      photograph "$udid" "$label-feed-$language" "$language" "$locale" --athlth-compatibility-tab=0 --athlth-store-demo-feed
    fi
  done
  save "$label"
  bounded 120 xcrun simctl shutdown "$udid" || true
}

# The pages of the Watch home, English first. Each language is saved at once.
watch_pages() { # udid|name
  local udid="${1%%|*}" name="${1#*|}" pair language locale
  echo "::notice::watch pictures on $name"
  bounded 300 xcrun simctl boot "$udid" 2>/dev/null || true
  bounded 600 xcrun simctl bootstatus "$udid" -b > /dev/null || true
  bounded 900 xcrun simctl install "$udid" "$APP"
  # The first launch is slow; it is thrown away.
  SMALLEST=0 photograph "$udid" warmup en en_US || true
  rm -f "$OUT/warmup.png"
  for pair in en:en_US nb:nb_NO; do
    language="${pair%%:*}"; locale="${pair#*:}"
    speak "$udid" watch "$language" "$locale"
    # The first page has a photo. The two others are dark and small.
    SMALLEST=60000 photograph "$udid" "watch-today-$language" "$language" "$locale" -athlth.debug.watchHomePage today
    SMALLEST=9000 SETTLE=20 photograph "$udid" "watch-start-$language" "$language" "$locale" -athlth.debug.watchHomePage start || true
    SMALLEST=9000 SETTLE=20 photograph "$udid" "watch-workouts-$language" "$language" "$locale" -athlth.debug.watchHomePage workouts || true
    [ "$language" = nb ] || SMALLEST=0 SETTLE=20 photograph "$udid" "watch-trial-$language" "$language" "$locale" \
      -athlth.debug.watchHomePage today -athlth.debug.watchBackdropInside YES || true
    save "watch, $language"
  done
  bounded 120 xcrun simctl shutdown "$udid" || true
  # Why did a widget stop? Only the reason is printed, not the whole report.
  python3 - <<'PY' || true
import collections, glob, json, os, time
seen = collections.Counter()
for path in glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/ATHLTH*.ips")):
    if time.time() - os.path.getmtime(path) > 7200: continue
    try: report = json.loads(open(path).read().split("\n", 1)[1])
    except Exception: continue
    names = [f.get("symbol", "") for t in report.get("threads", []) if t.get("triggered") for f in t.get("frames", [])]
    seen[(report.get("procName"), json.dumps(report.get("asi"))[:600], " < ".join(n for n in names if n)[:300])] += 1
for key, count in seen.most_common(8): print("::notice::Stopped", count, "times:", *key)
PY
}

if [ "$PLATFORM" = watch ]; then
  WATCH=$(pick watchOS "Series 12 (46mm)" "Series 11 (46mm)" "Series 10 (46mm)" "46mm" "Ultra 3")
  test -n "$WATCH"
  watch_pages "$WATCH"
else
  PHONE=$(pick iOS "iPhone 17 Pro Max" "iPhone 16 Pro Max" "Pro Max")
  PAD=$(pick iOS "iPad Pro 13-inch" "iPad Pro (12.9" "iPad Air 13-inch")
  test -n "$PHONE"; test -n "$PAD"
  # [ipad pages] takes only the English iPad pages and saves each one at once.
  if titled "ipad pages"; then
    udid="${PAD%%|*}"
    bounded 300 xcrun simctl boot "$udid" 2>/dev/null || true
    bounded 600 xcrun simctl bootstatus "$udid" -b > /dev/null || true
    bounded 900 xcrun simctl install "$udid" "$APP"
    bounded 60 xcrun simctl privacy "$udid" grant location "$BUNDLE" || true
    bounded 60 xcrun simctl location "$udid" set 59.9105,10.6846 || true
    photograph "$udid" "warmup" en en_US --athlth-compatibility-tab=0 || true
    rm -f "$OUT/warmup.png"
    speak "$udid" ipad en en_US
    page() { local file="$1"; shift; photograph "$udid" "ipad-$file-en" en en_US "$@" || true; save "iPad $file"; }
    page home --athlth-compatibility-tab=0
    page plan --athlth-compatibility-tab=1
    page insights --athlth-compatibility-tab=2
    page explore --athlth-compatibility-tab=3
    page library --athlth-compatibility-library=exercises
    exit 0
  fi
  # [ipad start] tries which panels an iPad opens with, with real taps.
  if titled "ipad start"; then
    # [writing] beside it only opens a conversation and writes in it.
    ONLY=()
    if titled "writing"; then
      rm -f "$OUT"/trial-*-3[0-9]-* "$OUT"/trial-*.txt
      ONLY=(-only-testing:StartTrial/StartTrial/test3Conversation)
    else
      rm -f "$OUT"/ipad-start-* "$OUT"/ipad-start.txt "$OUT"/trial-*
    fi
    defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false || true
    MINI=$(pick iOS "iPad mini")
    (cd "$HERE/ipad-start-trial" && xcodegen generate --quiet) || true
    for pair in "ipad|$PAD" "mini|$MINI"; do
      label="${pair%%|*}"; device="${pair#*|}"; udid="${device%%|*}"
      [ -n "$udid" ] || continue
      bounded 300 xcrun simctl boot "$udid" 2>/dev/null || true
      bounded 600 xcrun simctl bootstatus "$udid" -b > /dev/null || true
      bounded 900 xcrun simctl install "$udid" "$APP"
      speak "$udid" "$label" nb nb_NO
      (cd "$HERE/ipad-start-trial" && TEST_RUNNER_OUT="$OUT" TEST_RUNNER_APP="$BUNDLE" TEST_RUNNER_DEVICE_LABEL="$label" \
        bounded 2100 xcodebuild test \
        -project StartTrial.xcodeproj -scheme StartTrial -destination "id=$udid" -parallel-testing-enabled NO \
        ${ONLY[@]+"${ONLY[@]}"} -derivedDataPath "${RUNNER_TEMP:-/tmp}/StartTrial" 2>&1 | grep -E "Test Case|error:|Executed|\*\*" | tail -60) || true
      bounded 60 xcrun simctl spawn "$udid" log show --last 45m --style compact \
        --predicate 'category == "StartTrial"' 2>/dev/null | tail -300 > "$OUT/trial-$label-log.txt" || true
      save "iPad start trial, $label"
      bounded 120 xcrun simctl shutdown "$udid" || true
    done
    exit 0
  fi
  # A round with [only sign-in] in its title photographs just the first screen.
  if titled "only sign-in"; then
    # The shortest iPhone is made here when the machine does not have one.
    SMALL=$(pick iOS "iPhone SE" "iPhone 13 mini")
    if [ -z "$SMALL" ]; then
      for kind in "iPhone SE (3rd generation)" "iPhone 13 mini"; do
        made=$(bounded 120 xcrun simctl create "$kind" "$kind" 2>/dev/null | tail -1) || made=""
        [ -n "$made" ] && { SMALL="$made|$kind"; break; }
      done
    fi
    [ -n "$SMALL" ] || SMALL=$(pick iOS "iPhone 17e" "iPhone 16e" "iPhone 17")
    MINI=$(pick iOS "iPad mini")
    for pair in "big|$PHONE" "small|$SMALL" "mini|$MINI" "ipad|$PAD"; do
      label="${pair%%|*}"; device="${pair#*|}"; udid="${device%%|*}"
      [ -n "$udid" ] || continue
      if titled "iphones" && { [ "$label" = mini ] || [ "$label" = ipad ]; }; then continue; fi
      echo "::notice::Sign-in, $label: ${device#*|}"
      bounded 300 xcrun simctl boot "$udid" 2>/dev/null || true
      bounded 600 xcrun simctl bootstatus "$udid" -b > /dev/null || true
      bounded 900 xcrun simctl install "$udid" "$APP"
      speak "$udid" "$label" nb nb_NO
      # [opening] in the title follows the first seconds of the app instead.
      if titled "opening"; then
        opening "$udid" "$label"
        bounded 120 xcrun simctl shutdown "$udid" || true
        continue
      fi
      photograph "$udid" "signin-$label-nb" nb nb_NO --athlth-store-scene=welcome || true
      [ "$label" = big ] && { photograph "$udid" "signin-$label-en" en en_US --athlth-store-scene=welcome || true; }
      save "sign-in $label"
      bounded 120 xcrun simctl shutdown "$udid" || true
    done
    exit 0
  fi
  run iphone "$PHONE"
  bounded 300 xcrun simctl boot "${PHONE%%|*}" 2>/dev/null || true
  stills "${PHONE%%|*}"
  # A round with [stills] in its title leaves the video alone.
  if command -v ffmpeg >/dev/null && ! titled "stills"; then
    films "${PHONE%%|*}"
    bounded 120 xcrun simctl shutdown "${PHONE%%|*}" || true
  fi
  run ipad "$PAD"
fi
