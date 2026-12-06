# 3.1.6 resource and dead-code cleanup

- Reviewed the 3.1.6 source snapshot. 12 exact image duplicate groups account for 3,266,428 redundant source bytes before asset compilation. Watch and phone assets and icon appearances are separate logical resources; don't remove them just because their bytes match.
- The three machine calf raise WebP files are byte-identical to standing calf raise files (82,118 bytes). Preserve both exercise IDs, instructions, favorites and history; resolve the same three frames via a complete-pair fallback, preferring any later dedicated images. Keep the offline archive validator aligned and test missing frames.
- Removed unreachable private methods and view fragments from the application root, exercise editor, workout catalog and exercise library. No public APIs, migrations, compatibility records, persisted keys, privacy controls or tests were removed.
- Asset catalog hero roles remain distinct pending measurements from the compiled archive and an exhaustive reference audit. Source duplication does not establish duplicate installed Assets.car bytes.
- No TestFlight upload authorized by this cleanup. Existing exact-commit acceptance checks remain in force.

- Simplified the legacy TrainingPlanCreationView entry point to its already-active ATHLTHTrainingPlanBuilderFlow. Removed 838 lines of unreachable old plan editor code, including its private model and duplicate plan creation logic. All three public entry points still pass the identical source-choice and advanced-mode flags. Removed 30 more lines of unreachable AI draft editor state/storyboard UI; actual Coach and custom exercise editing remain unchanged.

## Second pass

Removed private unreferenced, non-annotated helpers after checking each enclosing Swift source file (Swift private access cannot extend to other files). No public interfaces, active recording paths, persistent keys or history migrations were removed. Source removals:
- ATHLTH/Views/ProductRootTabView.swift: 40 members, 1022 lines
- ATHLTH/Community/CommunityGroups.swift: 4 members, 86 lines
- ATHLTH/Planning/TrainingPlanBuilderFlow.swift: 2 members, 20 lines
- ATHLTH/Planning/AIProgramBuilderView.swift: 4 members, 51 lines
- Excluded the icon generator's master PNG from the application target; the generated iPhone, Watch and appearance icons remain unchanged.
- No TestFlight trigger. Routine checks must verify the result before claiming runtime equivalence.

## Automated measurement

Build ATHLTH now reports exact source duplicates, private single-reference review candidates, asset names without a literal Swift reference, and import counts. These are advisory, not deletion criteria. The simulator bundle is measured separately. TestFlight reports the optimized archive categories and signed IPA size as downloadable JSON artifacts, with no signing or release-gate changes. Device-specific App Store thinning and documents/cache sizes are not inferred. Tests cover byte identity, target category separation, symlink exclusion and report-only behavior.

## Watch and iPad pass

Removed only private helpers with one occurrence in their enclosing Swift source file. Existing workout session ownership, HealthKit recording, WatchConnectivity, live route/ghost pages, AOD dashboard, and iPad Studio startup/recovery paths remain untouched. Old iPad Plan Studio overview was no longer reachable (the active planStudioHome uses ATHLTHStudioPlannerHomeView).
- ATHLTHWatchExtension/WatchWorkoutManager.swift: 2 private members, 38 lines
- ATHLTH/Watch/MirroredWorkoutLiveView.swift: 1 private members, 14 lines
- ATHLTH/Studio/ATHLTHStudioEditorialDashboardView.swift: 1 private members, 4 lines
- ATHLTHWatchExtension/WatchRunWorkoutExperienceView.swift: 19 private members, 485 lines
- ATHLTH/Studio/ATHLTHStudioDashboardView.swift: 5 private members, 112 lines
- ATHLTH/Studio/ATHLTHStudioPlannerView.swift: 1 private members, 100 lines

Removed the remaining unreachable legacy iPad plan overview subtree (including its private duplicate drag/drop and scenario views/state; live ATHLTHStudioPlanCanvasView continues to own the active editor), retired dashboard header computations and unused Watch presentation state. Additional net source lines removed: 396. Existing public entry points, callbacks and active plan creation sheets remain identical.

## Profile, competitions and offline artwork pass

- ATHLTH/Challenges/ChallengeViews.swift: 13 unreferenced private members, 1046 lines removed.
- ATHLTH/Community/Community.swift: 1 unreferenced private members, 3 lines removed.
- ATHLTH/Profile/ProfilePerformanceViews.swift: 18 unreferenced private members, 1199 lines removed.
- ATHLTH/Planning/TrainingLibraryHomeView.swift: 4 unreferenced private members, 46 lines removed.
- ATHLTH/Home/HomePersonalRecentActivity.swift: 1 unreferenced private members, 138 lines removed.
- Build-time RepDB artwork coverage now recognizes eight reviewed aliases already used by the runtime resolver. All eight have complete native WebP sequences in this snapshot. Preserve original dataset JSON, IDs, shared image paths and fallback files when the native pair is missing. Archive validation checks the chosen pair and middle frame; added tests for alias coverage and shared fallback paths. No exercises or displayable images removed. Actual exported byte savings await archive measurement.

## Follow-up after legacy view removal

- ATHLTH/Challenges/ChallengeViews.swift: 8 newly unreferenced private helpers, 396 source lines removed.
- ATHLTH/Profile/ProfilePerformanceViews.swift: 11 newly unreferenced private helpers, 324 source lines removed.
- ATHLTH/Views/ProductRootTabView.swift: 2 newly unreferenced private helpers, 33 source lines removed.
- The full ordinary Build ATHLTH workflow now also runs the offline artwork packaging/verification regression suite, not only the TestFlight archive job. Design catalog identities remain intact pending comprehensive audit of persisted asset names and dynamic consumers.
