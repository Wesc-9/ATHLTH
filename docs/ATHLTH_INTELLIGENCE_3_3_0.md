# ATHLTH Intelligence 3.3.0 — PCC integration
## Baseline
3.3.0 build 166 starts from the latest 3.2.4 source (`6e3ba4da0099193f9258580dabc6dc822ebc5ca4`), including the modernized regression tests. 3.2.4 was not completed for TestFlight. No production schema changes or legacy refs are necessary.

## First implementation
- Boolean managed entitlement `com.apple.developer.private-cloud-compute` in the main app only, following Apple's documentation.
- Foundation Models `PrivateCloudComputeLanguageModel` guarded by iOS 27 runtime availability. Existing OS deployment targets unchanged.
- Per-request confirmation in the Coach strength workout intake card. Cloud is offered for an eligible individual strength draft (one requested alternative, no private-only or hybrid/shared workflow), and only receives confirmed enumerated focus/goal/experience, duration and official exercise catalog names for locally validated candidates. History-derived personalization is disabled for that explicit request; local or rule-based fallback uses the same history-free candidate pool. No model-generated exercise, load, schedule or live action is committed.
- Runtime fallback: PCC, if explicitly requested and available; otherwise local Apple model if available; otherwise deterministic recipe. The response identifies the actual selector or fallback. Cancelled requests cannot commit a selection.
- Administrator diagnostic sends a fictional 30-minute walk example, displays provider, result and latency. It does not use account or health data.
- Local-only existing functionality remains unchanged; PCC for other features requires a separate privacy-reviewed design.

## Signing and validation
App ID `com.wesc9.athlth` has been enabled by the account owner. The existing ephemeral App Store signing script requests fresh provisioning profiles during a future authorized upload. Signed validation IPA and capability checks now require the actual PCC entitlement for 3.3.0. Never strip the entitlement or bypass signing to make upload succeed.

Required CI: full Build ATHLTH, backend, Train/Hybrid and Watch, iPhone and iPad compatibility, optimized scrolling on both devices, all at the exact commit. No upload on branch creation. Test routing permutations and existing health/privacy guards; verify actual PCC on eligible physical iPhone/iPad including Norwegian, network loss, quota/service errors, unavailable hardware and cancellation. Verify ordinary local and rule-based planning without cloud access.

## Remaining work
Broader cloud-assisted chat, plan generation and adaptation, route selection and insight analysis are not yet enabled. Define separate opt-in data contracts and constrained output validation before exposing those features. Keep HealthKit/private history and live Audio Coach/Motion local until specifically reviewed. Real-device quality, quota, latency and provisioning must be verified before distribution.

## References
- https://developer.apple.com/documentation/foundationmodels/adding-server-side-intelligence-with-private-cloud-compute
- https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.private-cloud-compute
- https://developer.apple.com/help/account/reference/provisioning-with-managed-capabilities/

## Follow-up: bounded PCC admission
- The three existing PCC entry points share a process-local admission gate; a busy or quota-exhausted model does not enqueue a second request. The planning callers retain their existing fallback and cancellation contracts.
- Identical workout summaries skip both local and cloud selection. The administrator pilot displays Apple's reported daily quota status, without storing account data or inventing request counts.
- SDK compilation and quota-state simulation are still required. This is not a timeout mechanism or a guarantee about Apple's server-side request limits.

## Follow-up: account memory and deterministic history
- Independent local account preferences for form memory and conversation storage. The existing Coach memory sheet edits focus, goal, location and experience; clearing form choices preserves explicit exercise exclusions. Disabling conversation storage deletes saved chat and prevents new persistence; the open conversation remains usable.
- History searches support strict duration bounds and rolling day/week windows. The redundant model call that could only reproduce the deterministic query is removed. Existing health permission is retained; general async chat replies now recheck consent and cancellation before publication.
- Requires SDK build and UI/account-switch regression verification. No general arbitrary-data model tool is introduced.

## Follow-up: runtime controls and diagnostics
- Apple locale support is checked through the documented supportsLocale API for PCC ranking, diagnostics and general local chat.
- The existing engine calls use a cooperative cancellation deadline (15 seconds local, 25 seconds PCC). This waits for cancellation acknowledgement and is not a hard wall-clock guarantee. Critical live workout recording is independent of these calls.
- Device-wide Apple provider switches and process-local request counters are visible in the administrator center. Counters measure responses, errors, cancellations, deadlines and last elapsed duration, not validation outcomes or third-party and Vision requests. No personal data is logged.
- Optional local rankings skip Low Power Mode. Boolean alternatives and negations in history search are rejected rather than silently interpreted as conjunctions.
- Full SDK compilation and real-device verification remain required.

## Follow-up: use the actual private analysis snapshots
- The Coach service previously accepted local strength/running/plan snapshots without using them in its answer. Consent-scoped review now renders actual recorded data and marks 1RM as estimated, user-reported runs as such, missing metrics as missing, and planned sessions as planned. No model call is needed to reproduce these facts.
- Workout insight displays additional recorded strength and heart-rate metrics and bounded calculated pace; cache identity includes language and hashes its signature. Cancellation and account changes prevent stale results from being written. Signed-out insights are not cached.
- Goal review does not render missing body measurements as 0% progress. Strength summaries honor the selected window. History retains finished local sessions when their linked HealthKit summary is absent and avoids repeated linear lookup.
- PCC controls show an exhausted quota before requesting another model comparison; local generation remains available. No upload or signing change.

## Follow-up: live coaching and cross-feature safeguards
- Vision stays on-device; ambiguous equipment families and generic cable observations require manual confirmation. Added localized equipment synonyms and cancellation checks.
- Motion rejects inconsistent sensor clocks and refuses to attach uninterrupted cycle timing to interrupted evidence. No automatic set completion or competition scoring was added.
- Audio Coach no longer infers terrain across stale, invalid or future location fixes. Live prompts remain deterministic.
- Route interpretation and ranking discard stale request/account responses; outdoor pace estimates use distinct completed outdoor workouts only and the median. Explicit gait overrides contradictory model suggestions.
- Every shared draft revision uses the same personal pace/ghost sanitization as invitations. Account and cancellation checks are repeated between lobby creation requests; this is not an atomic transaction.
- Competition exercise registration remains restricted to the two supported catalog sources. No AI result scoring or autonomous invitation is introduced.
- Added targeted regression cases for Vision ambiguity, Motion clocks and evidence, Audio Coach terrain freshness and route intent. SDK, simulator and physical verification remain necessary.
