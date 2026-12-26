#!/usr/bin/env bash
# Same unsigned physical-device Release archive for preflight and TestFlight.
set -euo pipefail
: "${RUNNER_TEMP:?}"
LOG="$RUNNER_TEMP/athlth-release-archive.log"
START=$(date +%s)
echo "Release archive started; CPU and memory:"
sysctl hw.logicalcpu hw.memsize
xcodebuild -version
# Fresh, job-local output. No cross-commit compiled app cache.
# macOS ships Bash 3.2: with nounset, expanding an empty array fails.
# Keep the base array non-empty in both ordinary and internal archives.
ARCHIVE_ARGS=(
  -project ATHLTH.xcodeproj
  -scheme ATHLTH
  -clonedSourcePackagesDirPath "$RUNNER_TEMP/ATHLTHSourcePackages"
  -configuration Release
  -destination 'generic/platform=iOS'
  -derivedDataPath "$RUNNER_TEMP/ATHLTHReleaseDerivedData"
  -archivePath "$RUNNER_TEMP/ATHLTH.xcarchive"
  -showBuildTimingSummary
  -IDEBuildingContinueBuildingAfterErrors=YES
  CODE_SIGNING_ALLOWED=NO
  CODE_SIGNING_REQUIRED=NO
  COMPILER_INDEX_STORE_ENABLE=NO
  DEVELOPMENT_TEAM="${APPLE_TEAM_ID:-D3AX7B6RMW}"
)
if [ "${ATHLTH_GARMIN_INTERNAL_TEST:-0}" = "1" ]; then
  # Garmin's personal API is for the owner's own use. Only these branches may
  # include it, and the workflow then forces an internal-only export.
  case "${GITHUB_REF:-}" in
    refs/heads/release/v3.0.3|refs/heads/release/v3.3.9|refs/heads/release/v3.4.0|refs/heads/release/v3.4.1) ;;
    *) echo "Garmin internal test is not allowed on this branch" >&2; exit 1 ;;
  esac
  ARCHIVE_ARGS+=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) ATHLTH_GARMIN_PERSONAL ATHLTH_GARMIN_INTERNAL_TEST')
fi
xcodebuild "${ARCHIVE_ARGS[@]}" archive > "$LOG" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' INT TERM EXIT
while kill -0 "$pid" 2>/dev/null; do
  sleep 30
  if kill -0 "$pid" 2>/dev/null; then
    echo "::notice::Release archive still running after $((($(date +%s)-START)/60)) min"
    tail -n 6 "$LOG" | cut -c 1-500
  fi
done
status=0
wait "$pid" || status=$?
trap - INT TERM EXIT
if [ "$status" -ne 0 ]; then
  # The tail alone can miss the actual compiler message.
  echo "Compiler errors:"
  grep -A 8 -E "(^|[ :-])error: " "$LOG" | cut -c 1-600 | head -n 200 || true
fi
tail -n 160 "$LOG" | cut -c 1-2000
echo "Release archive elapsed seconds: $(($(date +%s)-START))"
if [ "$status" -ne 0 ]; then exit "$status"; fi
test -d "$RUNNER_TEMP/ATHLTH.xcarchive/Products/Applications/ATHLTH.app"
