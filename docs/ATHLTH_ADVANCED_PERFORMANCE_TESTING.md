# ATHLTH advanced performance testing — 3.0.9

## What is implemented

- GitHub Actions **ATHLTH Home and Library Scroll Performance** runs the existing scroll XCTest metrics separately on iPhone and iPad simulators, plus three launch measurements using XCTApplicationLaunchMetric.
- Artifacts: native xcresult, xcresulttool summary and raw metrics JSON, Git commit and Xcode version. The automatic baseline now uses optimized Release simulator compatibility fixtures with synthetic data and ENABLE_TESTABILITY=YES. Debug remains selectable for comparison with the prior baseline. Neither is a physical Release device benchmark; compare only like configurations.
- Pushes matching the workflow paths automatically select Release and Time Profiler after the unprofiled baseline; workflow_dispatch inputs select build_configuration (Release or Debug), instruments_profile (none, time-profiler, hitches, allocations, leaks) and instruments_area (home, library). Baseline runs first without profiler overhead. An independent 90-second XCTest workload is started; the recorder attempts to attach to the exact job-owned simulator's ATHLTH process and record 45 seconds. Missing tools, attachment failure, failed workload or empty trace TOC are failures, not passes.
- Instruments artifacts contain raw .trace, metadata, trace table of contents and workload logs. A successful trace capture is NOT a verified performance result: check that the trace includes ATHLTH and the relevant active workload, and inspect the sample data. The test logs include begin/end timestamps. Trace and workload time windows may differ.
- SwiftUI and energy profiles are reserved for physical-device use. Not all Instruments templates work on all simulator/device/SDK combinations. Never replace an unavailable template with an unrelated metric.

## Physical device protocol (iPhone/iPad with ProMotion)

Use the same exact commit, optimized development/profile build with matching dSYM, same OS and device, fixed test fixture and consistent thermal state, brightness, power conditions and network. Use a dedicated test account with synthetic data. Disable Low Power Mode and Accessibility > Motion > Limit Frame Rate for the unrestricted refresh experiment. Record if any setting differs. Do not disable accessibility settings for actual production users.

With Xcode selected, list devices and templates:
```sh
xcrun xctrace list devices
xcrun xctrace list templates
```

Install and open the profile build on the explicit device. From the repo root, attach to the running app, replacing DEVICE_ID with the actual Instruments device identifier:

```sh
python3 scripts/profile_athlth.py --device DEVICE_ID --target-kind physical --profile time-profiler --scenario home --seconds 60 --output traces/home-cpu
```

Repeat in unique output directories with hitches, swiftui, allocations, leaks and energy. If the selected template requires a system-wide capture, use --all-processes only on a dedicated test device. If a template is unavailable in the CLI, use Instruments GUI to create a custom template or record manually; do not claim the missing trace exists. Power Profiler can be added as an instrument in the GUI; the on-device power recording workflow can also be used. Keep energy tests separate from heavy profiling. See Apple documentation: https://developer.apple.com/documentation/xcode/measuring-your-app-s-power-use-with-power-profiler

## Test matrix

| Scenario | Procedure | Instruments |
|---|---|---|
| Home | 60 s repeated scrolling; then 60 s idle | Hitches, Time Profiler, SwiftUI |
| Exercise library | 60 s scroll; open/close ten exercise details; repeat | Hitches, Allocations, Leaks, SwiftUI |
| Training | Synthetic run and strength session; 90 s live display, pause/resume, finish and review | Time Profiler, SwiftUI, Allocations |
| Maps/routes | Open route list/detail, pan/zoom, close; repeat ten times | Hitches, Allocations, Leaks |
| Community and synchronization | Refresh synthetic feed, navigate, test offline/reconnect | Time Profiler, SwiftUI |
| Startup | Fresh process launch, local restore, then background sync | Time Profiler, App Launch |
| Energy | Separate 10 minute idle and representative 10 minute workout with identical conditions | Power Profiler / Energy Log |

Only Home/library and fixture launch are automated here. Remaining scenarios need a physical device or additional scenario automation. Never run a synthetic recording against a real HealthKit account or production workout.

## Analysis / acceptance

- Animation Hitches: hitch time, hitch ratio and missed frame deadlines, correlated with scrolling and existing app signposts.
- Time Profiler: expensive main-thread stacks; look for 15-second periodic work and image decoding; inspect symbolicated frames.
- SwiftUI: long body updates, update groups, cause/effect graph and view invalidation frequency.
- Allocations: compare persistent bytes and high-water marks after repeated navigation; identify allocation stacks.
- Leaks: inspect detected leaks and ownership. A clean Leaks run does not rule out retained but reachable memory.
- Energy: compare app CPU/GPU and system power on the same physical device; record duration and conditions.
- 120 Hz: 8.33 ms frame budget, measure on physical ProMotion display. DisplayLink cadence and preferred intervals are not rendered FPS. Correlate with Instruments hitches/frame data, and compare adaptive versus explicit high-rate diagnostic runs separately. Explicit request is 80–120 Hz with preferred 120 during an instrumented active scroll phase only; at idle the test requests 10–60 Hz with preferred 30. Power/thermal constraints revert the request. Production remains adaptive.

Retain baseline artifacts from comparable hardware, OS, build configuration and scenario. No numeric regression gate is enabled until a stable baseline is established; missing measurements are not zero. Raw traces may contain sensitive runtime information; keep local or in private, short-lived test artifacts only. Do not commit trace files, signpost data or personal health information.

This setup does not upload to TestFlight or change workout ownership, HealthKit, GPS or sync behavior.

## Scroll-work policy

Only speculative thumbnail warming and background display projection refreshes use a bounded one-second quiet wait. Optional offline media preparation may wait one second, then continues if the same account and connectivity still permit it. Visible artwork, explicit refresh, local plan persistence, workout capture, GPS, heart rate, recording ownership and sync are not gated. Remote artwork uses at most three concurrent download/decode lifetimes; existing cache/private URL semantics are retained. Instruments signposts InteractiveScroll, LobbyRoomRefresh and LobbyPaceRefresh identify the relevant intervals. The shared workout lobby retains its polling cadence and freshness/permission checks; equal history, chat and pace goal results do not trigger redundant state writes. The exact cause of the previously reported periodic stutter still requires trace analysis.

## Recorder deadline recovery

If xctrace exceeds its requested duration plus 30 seconds, the recorder first sends SIGINT to its own process group and allows 60 seconds for a trace flush. Further escalation is limited to that process group. An exported interrupted trace is explicitly partial and the profile still fails; do not infer complete measurements from it. The baseline pass and workload exit status are logged independently, and packaged ProMotion is checked even if the recorder fails.
