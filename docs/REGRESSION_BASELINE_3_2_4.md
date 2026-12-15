# ATHLTH 3.2.4 regression test baseline

## Required release checks
Keep all six exact-commit workflows: build/XCTest, backend regressions,
hybrid engine and Watch build, iPhone smoke, iPad smoke, Home/library scroll.
Signed archive verification and Apple upload remain separate mandatory checks.
No one-time exceptions are inherited. A test-only change does not authorize upload.

## Update rules
- Each approved behavior change must update the relevant behavioral contract and
  its positive/negative tests in the same change. Never loosen thresholds,
  skip assertions or delete tests simply because a release fails.
- Test stable IDs, execution recipes, target values, access decisions and
  actual interaction. Text/order assertions remain appropriate for approved
  localization and explicit navigation requirements; use stable accessibility
  identifiers for UI navigation and retain real taps and scroll measurements.
- Keep source IDs, authored targets, phase order and single recording owner
  across the unified engine. Test normalization idempotence and explicit gait.
- Check new backend SQL fixtures in the disposable, rolled-back local database;
  a migration replay alone does not prove RLS, moderation or revision behavior.
- For each new feature, document the simulator evidence and device-only checks.
  Motion gestures, HealthKit recording, battery and Watch/iPhone disconnection
  require physical-device validation; passing synthetic tests is not evidence
  of hardware accuracy or battery improvement.

## Coverage inventory (reviewed snapshot c97d8597)
| Area | Existing evidence | New coverage / open verification |
|---|---|---|
| Universal engine / Coach | UnifiedWorkout, LiveWorkoutEngineRouter, CoachChatWorkout | Explicit gait, canonical idempotence, passive recovery; verify complete CI |
| Workout overview / builder | WorkoutStudioStepEditorSelection, HomeScrollPerformance | Inline rows, adjustment and full sequence; keep measured scroll |
| Library / marketplace | UnifiedLibraryNavigation, ExerciseMarketplaceNaming, unified_library_marketplace_rls | Wire SQL to backend gate; current v6, pending revisions, exact imported revision, blocked creator |
| PT | ProfileHeroIdentityLayout | SQL checks for own pending application, private evidence, self-review, ineligible rating, verified and expired badge; positive eligible-client rating and admin review still need integration fixture |
| Train Together | planned_group_recipe_collaboration, train_together_rls, planned_group_workout_lobby | Wire existing lobby test into backend gate |
| Health privacy | private_health_profile_sync | Wire existing synthetic-account test into backend gate |
| Motion / Watch | HeadMotionLab, RepMotionDetector, hybrid/Watch builds | Existing synthetic gesture and rowing coverage; physical sensor and hand-free sessions remain outstanding |
| Performance | iPhone/iPad smoke, HomeScrollPerformance | Retain thresholds, real scrolling; physical battery/thermal and long-session measurement outstanding |

Other SQL suites not yet called by the backend workflow require separate
fixture review before activation, especially tests that assume a pre-existing
account. No production database changes or real account data are needed.
