# ACTIVE ATHLTH DEVELOPMENT (2027-01-02 — 3.4.8)
- Current active development: `release/v3.4.8`, marketing version 3.4.8, build 185. All new code, fixes, tests and release workflow changes belong exclusively here.
- 3.4.8 continues the external-tester line. The private Garmin test stays out of it: never add this branch to the Garmin allow lists, and never force an internal-only export.
- No inherited TestFlight exceptions. Do not upload 3.4.8 without new explicit user authorization and the ordinary release gates. Creating this branch does not upload.

---

# FROZEN: ATHLTH 3.4.7 (2027-01-02)
- Development of 3.4.7 took place in `release/v3.4.7`, marketing version 3.4.7, build 184. Frozen; no further changes here.
- 3.4.7 build 184 was uploaded to Apple (internal-only, TestFlight run 53300903218, commit 2f73b45) with a user-authorized one-time exception. Backend regressions passed on that commit (run 53300903297). Build ATHLTH failed (run 53300903338). iPhone smoke, iPad smoke and hybrid XCTest were cancelled so a Mac could start the archive, and had not passed. It is frozen at `f1cdc95a7becc5db181345dbed18fc1ec44a044b` (only AGENTS.md differs from the uploaded commit, no app code) in `release/v3.4.7`, `locked/v3.4.7` and `backup/v3.4.7-locked`. Never move or modify these refs.
- 2027-01-02: The owner asked for one internal-only TestFlight upload of 3.4.7 build 184 as an exception, without extra tests, only for himself. The first archive (run 53290645458) failed to compile and uploaded nothing. The retry (run 53296277112) failed on a Swift 6 isolation error in the place search and uploaded nothing. The third attempt, exact parent 3071d517f69719a3a87c316d469419d72076822b, uploaded. Privacy/storage checks, archive, signing, Apple validation, exact-head and duplicate protections were retained. No external testers and no App Store release. A later upload needs a new build number (185 or later), new owner authorization and the ordinary gates.
- 2027-01-02: 3.4.7 build 184 was uploaded to Apple (internal-only, TestFlight run 53300903218, commit 2f73b45). The one-time request is used up.

---

# FROZEN: ATHLTH 3.4.6 (2026-12-31)
- Development of 3.4.6 took place in `release/v3.4.6`, marketing version 3.4.6, build 183. Frozen; no further changes here.
- 3.4.6 build 183 was uploaded to Apple (internal-only, TestFlight run 53016644091, commit 32af8a4) with a user-authorized one-time exception. Build ATHLTH (unit and UI tests) and backend passed on the same app code (544f7a8); XCTest, Watch build and iPhone smoke had not finished when it was frozen. It is frozen at `dd970191fc1c471e8c90c05c63d9ca77193c44a6` (only AGENTS.md differs from the uploaded commit, no app code) in `release/v3.4.6`, `locked/v3.4.6` and `backup/v3.4.6-locked`. Never move or modify these refs.
- 2026-12-31: The owner asked for one internal-only TestFlight upload of 3.4.6 build 183 as an exception, without extra tests, only for himself. Exact parent 544f7a8f19c4f93395bf5e4b6426279d71ce416e. Build, XCTest, Watch build and iPad smoke had passed on c39ce76 except one simulator image timeout that passed in Build; the later set editor and Watch set page had not finished CI. One attempt, queued once more only when no Mac started. Privacy/storage checks, archive, signing, Apple validation, exact-head and duplicate protections are retained. No external testers and no App Store release. The external 3.4.6 upload needs a new build number (184 or later), new owner authorization and the ordinary gates.
- 2026-12-31: 3.4.6 build 183 was uploaded to Apple (internal-only, TestFlight run 53016644091, commit 32af8a4). The one-time request is used up.

---

# FROZEN: ATHLTH 3.4.5 (2026-12-30)
- Development of 3.4.5 took place in `release/v3.4.5`, marketing version 3.4.5, build 182. Frozen; no further changes here.
- 3.4.5 build 182 was uploaded to Apple (internal-only, TestFlight run 52713014474, commit d81672f) with a user-authorized one-time exception. The app tests had passed on the same app code (3965205). It is frozen at `79d5946b8ffe6404f2bd65ed31ec2edc6f290a31` (only AGENTS.md differs from the uploaded commit, no app code) in `release/v3.4.5`, `locked/v3.4.5` and `backup/v3.4.5-locked`. Never move or modify these refs.
- 2026-12-30: The owner asked for one internal-only TestFlight upload of 3.4.5 build 182 as an exception, without extra tests, only for himself. Exact parent 39652059a53f7ad48b80266982ebd1ad9a8ef5d7, where build, backend, XCTest, Watch build, iPad smokes and iPhone standard and large had passed (iPhone mini and compact do not run). One attempt, queued once more only when no Mac started. Privacy/storage checks, archive, signing, Apple validation, exact-head and duplicate protections are retained. No external testers and no App Store release. A later upload needs a new build number (183 or later), new owner authorization and the ordinary gates.
- 2026-12-30: 3.4.5 build 182 was uploaded to Apple (internal-only, TestFlight run 52713014474, commit d81672f). The one-time request is used up.

---

# FROZEN: ATHLTH 3.4.4 (2026-12-29)
- Development of 3.4.4 took place in `release/v3.4.4`, marketing version 3.4.4, build 181. Frozen; no further changes here.
- 3.4.4 build 181 was uploaded to Apple (internal-only, TestFlight run 52579025711, commit a2cfbed) with a user-authorized one-time exception without the app tests. It is frozen at `790eff974a4ff2ac96b51d5f2e88e94df3a1578a` (only AGENTS.md differs from the uploaded commit, no app code) in `release/v3.4.4`, `locked/v3.4.4` and `backup/v3.4.4-locked`. Never move or modify these refs. The app tests have not passed on that code; run them on 3.4.5 and fix anything they find there.
- 2026-12-29: The owner asked for one internal-only TestFlight upload of 3.4.4 build 181 as an exception, only for himself. Exact parent 4613788165fe8636e4945ea2c437aac416f19dbb, first attempt only. Only the backend checks were green on that commit; the app build, XCTest and smoke tests had not run. Privacy/storage checks, archive, signing, Apple validation, exact-head and duplicate protections are retained. No external testers and no App Store release. The external 3.4.4 upload needs a new build number (182 or later) and the ordinary gates.
- 2026-12-29: That attempt (run 52557186271) stopped at a Swift compile error in the club match result card, and nothing was uploaded. The fix and one retry fulfil the same owner request: internal-only build 181, exact previous head d6b608e229e676de9174521d143e47001f57438e, first attempt only, same protections.
- 2026-12-29: The retry (run 52569075382) never got a Mac runner and uploaded nothing. New attempt of the same request, no app changes: exact previous head 84882840082c9c952506b7424c3655600a184150, first attempt only, same protections.
- 2026-12-29: Run 52572252779 never got a Mac runner and uploaded nothing. New attempt of the same request, no app changes: exact previous head 79fa29b48df0257eff76cce7b8e3c6daacc1ce0e, same protections.
- 2026-12-29: Run 52575867848 never got a Mac runner and uploaded nothing. New attempt of the same request, no app changes: exact previous head d7055d19a69aa7e0ad0ea8e3dbd6cee164cf0b3d, same protections. GitHub cancels a job after 15 minutes without a free Mac; testflight-mac-queue.yml queues the same run once more (30 minutes in all) only when no step ran.
- 2026-12-29: 3.4.4 build 181 was uploaded to Apple (internal-only, TestFlight run 52579025711, commit a2cfbed). The one-time request is used up. The app tests had not run on this code; run them now. Any later upload needs a new build number (182 or later), new owner authorization and the ordinary gates.

---

# FROZEN: ATHLTH 3.4.3 (2026-12-29)
- Development of 3.4.3 took place in `release/v3.4.3`, marketing version 3.4.3, build 180. Frozen; no further changes here.
- 3.4.3 build 180 was uploaded to Apple (internal-only, TestFlight run 52496131466) with a user-authorized one-time exception. It is frozen at `6226048d2646e9f1fc1e85ea3294df722076e2f5`, the uploaded commit, in `release/v3.4.3`, `locked/v3.4.3` and `backup/v3.4.3-locked`. Never move or modify these refs. iPhone standard, iPad 11-inch and both iPad Release smokes had not passed on that code; run them on 3.4.4.
- 2026-12-29: The owner asked for one internal-only TestFlight upload of 3.4.3 build 180 as an exception, only so he can check the newest changes. Exact parent 5ef234e0da03dd7dfcda711c0135261234e1cc81, first attempt only. On that commit build, backend and XCTest were green, plus iPhone large and iPad 13-inch smoke; iPhone standard, iPad 11-inch and both iPad Release smokes had not passed (GitHub assigned no Mac runner or the simulator hung). Privacy/storage checks, archive, signing, Apple validation, exact-head and duplicate protections are retained. No external testers and no App Store release. The external 3.4.3 upload needs a new build number (181 or later) and the ordinary gates.

---

# FROZEN: ATHLTH 3.4.2 (2026-12-28)
- Development of 3.4.2 took place in `release/v3.4.2`, marketing version 3.4.2, build 179. Frozen; no further changes here.
- 3.4.2 build 179 was uploaded to Apple for external testing (TestFlight run 52245870560) after all required tests passed. It is frozen at `7f5d6dcddd65baebb9c251fe1087af2c68455537`, the uploaded commit, in `release/v3.4.2`, `locked/v3.4.2` and `backup/v3.4.2-locked`. Never move or modify these refs.

---

# FROZEN: ATHLTH 3.4.1 (2026-12-26)
- Development of 3.4.1 took place in `release/v3.4.1`, marketing version 3.4.1, build 178. Frozen; no further changes here.
- 3.4.0 build 177 was uploaded to Apple (internal-only, TestFlight run 51863000095) with a user-authorized one-time exception without the acceptance tests. The full test suite has not passed on that code; run it on 3.4.1. It is frozen at `8893b7125458c27633c59e85faff42b29d0e2e94`, the uploaded commit, in `release/v3.4.0`, `locked/v3.4.0` and `backup/v3.4.0-locked`. Never move or modify these refs.
- No inherited TestFlight exceptions. Do not upload 3.4.1 without new explicit user authorization and the ordinary release gates.

---

# FROZEN: ATHLTH 3.4.0 (2026-12-25)
- Development of 3.4.0 took place in `release/v3.4.0`, marketing version 3.4.0, build 177. Frozen; no further changes here.
- 3.3.9 build 176 was uploaded to Apple (internal-only, TestFlight run 51790813837, commit 30d5a98) with a user-authorized one-time exception without the acceptance tests. It is frozen at `c4f45152d9c711d6e803b4b70559030bd365997d` (one test file differs from the uploaded commit, no app code) in `release/v3.3.9`, `locked/v3.3.9` and `backup/v3.3.9-locked`. Never move or modify these refs. The full test suite had not passed on that code when it was frozen; fix anything it finds on 3.4.0.
- 2026-12-26: The owner explicitly asked to stop the tests and upload 3.4.0 build 177 to TestFlight as an exception. Internal-only, exact parent f92080d166ddeea6497afbef3231ca3b2d13535b, first attempt only. Privacy/storage checks, archive, signing, Apple validation, exact-head and duplicate protections are retained. No external testers and no App Store release. The full acceptance suite has not passed on this code. All later uploads need new authorization and the ordinary gates.
- No inherited TestFlight exceptions. Do not upload 3.4.0 without new explicit user authorization and the ordinary release gates.

---

# FROZEN: ATHLTH 3.3.9 (2026-12-24)
- Development of 3.3.9 took place in `release/v3.3.9`, marketing version 3.3.9, build 176. Frozen; no further changes here.
- 3.3.8 build 175 was uploaded to Apple (internal-only, TestFlight run 51560608708) with a user-authorized one-time exception without the acceptance tests. The full test suite has not passed on that code; run it on 3.3.9. It is frozen at `7854608076e059882de1b0db5490dc01288fe0f2` in `release/v3.3.8`, `locked/v3.3.8` and `backup/v3.3.8-locked`. Never move or modify these refs.
- No inherited TestFlight exceptions. Do not upload 3.3.9 without new explicit user authorization and the ordinary release gates.
- 2026-12-25: The owner explicitly asked for one TestFlight upload of 3.3.9 build 176 as an exception without tests. Internal-only, exact parent 683ab607aa84c8305b635e911f8f99f495a27a34, first attempt only. Privacy/storage checks, archive, signing, Apple validation, exact-head and duplicate protections are retained. No external testers and no App Store release. All later uploads need new authorization and the ordinary gates.

---

# FROZEN: ATHLTH 3.3.8 (2026-12-23)
- Development of 3.3.8 took place in `release/v3.3.8`, marketing version 3.3.8, build 175. Frozen; no further changes here.
- 3.3.7 build 174 was uploaded to Apple (internal-only, TestFlight run 51411583993). Build and unit tests, backend, hybrid and all iPhone smoke tests were green; the last iPad test (11-inch Release smoke) was skipped at the owner's request. It is frozen at `3a1189c37ab9faa9a0937019fb5f0a53a58006a3` in `release/v3.3.7`, `locked/v3.3.7` and `backup/v3.3.7-locked`. Never move or modify these refs.
- No inherited TestFlight exceptions. Do not upload 3.3.8 without new explicit user authorization and the ordinary release gates.
- 2026-12-24: The owner explicitly asked for one quick internal-only TestFlight upload of 3.3.8 build 175 without tests, because only he will test it. Exact parent b902ad7d7843876144640f3d4911eefaf8a51368, first attempt only. Privacy/storage checks, archive, signing, Apple validation, exact-head and duplicate protections are retained. No external testers and no App Store release. All later uploads need new authorization and the ordinary gates.
- 2026-12-24: That attempt (run 51505518998) never got a Mac runner and uploaded nothing. The owner asked to fix the errors and start again: one retry of the same internal-only build 175, exact parent a35dc0630833a452e89c55f797f11c9685c7dcee, first attempt only, same protections.
- 2026-12-24: The retry (run 51549976089) never got a Mac runner either and uploaded nothing, because the automatic tests took the runners. The owner then said to send it without tests as an exception: one second retry with exact parent d8849867ee421db8f3024888fc21f9be105dda6c, the same protections, and no Mac test workflows for that one push.

---

# FROZEN: ATHLTH 3.3.7 (2026-12-22)
- Development of 3.3.7 took place in `release/v3.3.7`, marketing version 3.3.7, build 174. Frozen; no further changes here.
- 3.3.6 build 173 was uploaded to Apple (internal-only, TestFlight run 51174306827) with a user-authorized one-time exception without the full acceptance suite. It is frozen at `9f429c56e31fca4e0e79e4f31cebf2aa1b216fe8` in `release/v3.3.6`, `locked/v3.3.6` and `backup/v3.3.6-locked`. Never move or modify these refs.
- No inherited TestFlight exceptions. Do not upload 3.3.7 without new explicit user authorization and the ordinary release gates.
- 2026-12-23: The owner asked for 3.3.7 build 174 on TestFlight for his own testing (internal-only export), and then chose the full release gate instead of a test exception. Upload only after all required exact-commit workflows are green. Earlier attempts uploaded nothing (runs 51329581777, 51332913234, 51337047277). No external testers and no App Store release. All later uploads need new authorization.
- 2026-12-23: The owner then asked for one exception: upload without the last iPad test (11-inch Release smoke). Exact parent 8958370f5597899546d45ff6df67def267d3ee61, where build and unit tests, backend, hybrid and all iPhone sizes must be green, first attempt only, and no app code may differ. The three other iPad jobs passed.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-20 — 3.3.4)
- Current active development: `release/v3.3.4`. All new code, fixes, tests and release workflow changes belong exclusively here.
- Freeze 3.3.3 at the exact `release/v3.3.3` snapshot in `release/v3.3.3`, `locked/v3.3.3`, and `backup/v3.3.3-locked`. Never move or modify these refs. Freeze is repository policy and independent refs, not administrator-enforced branch protection.
- 3.3.4 is a development branch, not a verified binary. Do not initiate TestFlight upload without fresh explicit user authorization and all required exact-commit release gates, physical archive, signing, Apple validation and duplicate/current-head protections. No inherited TestFlight exceptions.
- 2026-12-20: User explicitly authorized one external TestFlight beta attempt for invited friends, ATHLTH 3.3.4 build 171. Exact parent ee22576e28eef5aab472fc0097cd31c046dd68d7; first push only, no automatic retries. Defer full acceptance tests, retain targeted recovery privacy, account media cleanup and AI request budget checks, physical-device compilation, archive/library checks, signing, Apple validation, exact-head and duplicate protections. Standard TestFlight export (not internal-only); Apple external Beta App Review and group assignment remain separate, no public App Store release. Later pushes/reruns restore full six gates. No backend migrations deployed.
- 2026-12-20: User reauthorized one external TestFlight build 171 retry for friends after run 50682875102 failed Swift compilation before signing and upload (upload skipped). Exact parent db3d9a4a194828a50fbcbfb86dd1148fe8c4e701; fix Coach plan preview by resolving its AI draft session into the real PlannedSession and using the shared workout category symbol and preview. Same one-push test exception (three targeted privacy/budget checks); retain archive, signing, Apple validation, exact-head and duplicate protections, permit only the verified failed predecessor. No internal-only restriction or public App Store release. Future pushes/reruns restore ordinary gates.
- 3.3.4 Coach plan intake: primary goals are walking, running and strength. Strength preferences are ordered muscle groups, included activity (strength only, strength + walking, strength + running, or strength + both), experience level, then training place. Hybrid inclusion must generate matching executable workouts while preserving library validation and existing workout ownership.
- Preserve all previous locked versions, privacy and single workout ownership. No merge from divergent main or older releases. Backend review SQL remains unapplied unless separately authorized.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-19 — 3.3.3)
- Current active development: `release/v3.3.3`, marketing version 3.3.3, build 170. All new app code, fixes, tests and release workflow changes belong exclusively here.
- Freeze 3.3.2 build 169 at `115c95020deb19c43a890e72991df8480a75b64e` in `release/v3.3.2`, `locked/v3.3.2`, and `backup/v3.3.2-locked-before-v3.3.3`. Never move or modify these refs. Freeze is repository policy and independent refs, not administrator-enforced branch protection.
- TestFlight run 50418213461 successfully compiled, signed, validated and uploaded build 169 to Apple with a user-authorized one-time internal-only acceptance-test exception; tester availability is separate and unverified. Do not inherit that exception. All six ordinary exact-commit CI gates, physical archive, signing, Apple validation and fresh explicit user authorization are required before any 3.3.3 TestFlight upload. Branch creation must not initiate upload.
- Preserve all previous locked versions, privacy and single workout ownership. No merge from divergent main or older releases. Backend review SQL remains unapplied unless separately authorized.
- 2026-12-20: user explicitly authorized one internal-only TestFlight attempt of build 170 without additional acceptance tests, exact parent 00cc1195d4c184898864bac04940cb3891fa53a2. Require physical-device archive compilation, signing, validation, Apple upload validation, exact-head and duplicate protections. Skip ordinary acceptance jobs only on the exact authorized first push; subsequent pushes and reruns restore all six gates. No external distribution.
- 2026-12-20: user explicitly authorized one fresh internal-only build 170 retry without acceptance tests on exact parent a59d9bbedb6b987cc4ebea41aa7a157b99f44d50, including the optional private sleep goal. Run 50555935550 failed archive compilation, and upload was skipped. Preserve physical archive, signing, Apple validation, exact-head and duplicate protection. No external distribution; all later pushes/reruns restore ordinary gates.
- Initial 3.3.3 is a new development baseline, not a separately verified binary.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-17 — 3.3.2)
- Current active development: `release/v3.3.2`, marketing version 3.3.2, build 169. All new app code, fixes, tests and release workflow changes belong exclusively here.
- Freeze 3.3.1 build 167 at `009ca1dac9c3557026f5ea1030868991bad66f87` in `release/v3.3.1`, `locked/v3.3.1`, and `backup/v3.3.1-locked-before-v3.3.2`. Never move or modify these refs. Freeze is repository policy and independent refs, not administrator-enforced branch protection.
- TestFlight run 50073212258 successfully compiled, signed, validated and uploaded build 167 to Apple. It used a user-authorized internal-only acceptance-test exception; tester availability is separate and not verified. Do not inherit that exception. All six ordinary exact-commit CI gates, physical archive, signing, Apple validation and fresh explicit user authorization are required before any 3.3.2 TestFlight upload. Branch creation must not initiate upload.
- 2026-12-18: user explicitly authorized a fresh one-time internal-only TestFlight upload of build 169 without acceptance tests for personal testing. Exact prior remote head 0a3cb06f2cf1c41bb6f6da0cc7c55fbe3410f8f4; compilation, signed archive, Apple validation and current-head protections remain mandatory. Ordinary CI gates resume for later pushes/reruns. Backend review SQL is not deployed.
- User authorized a single new internal-only build 169 retry after confirmed compile failure in run 50389264699; prior upload was skipped. Preserve archive, signing, Apple validation, exact-head and duplicate-upload guards. No standing exception.
- 2026-12-19: user renewed the one-time internal-only build 169 TestFlight request without acceptance tests. Previous run 50397250932 failed to compile ProductRootTabView and did not upload. Keep compilation, archive, signing, Apple validation, current-head and duplicate-upload protections; ordinary acceptance gates resume on all subsequent pushes and reruns.
- 2026-12-19: user reauthorized a one-time internal-only build 169 retry after run 50415426393 failed archive compilation in profile lifecycle/observation; actual upload was skipped. Use published history updates (PhoneWorkout is not Equatable) and separated lifecycle handlers. Retain compilation, signing, archive validation, Apple validation, current-head and duplicate-upload safeguards; ordinary acceptance gates resume on later pushes and reruns.
- Preserve all previous locked versions, privacy and single workout ownership. No merge from divergent main or older releases.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-15 — 3.3.0)
- Active release: `release/v3.3.0`, marketing version 3.3.0, build 166. User explicitly elected to abandon the pending 3.2.4 release and continue from its latest source commit `6e3ba4da0099193f9258580dabc6dc822ebc5ca4`. It is a development baseline, not a verified TestFlight build. Preserve release/v3.2.4 at this snapshot and all earlier locked versions; do not upload or modify older versions.
- All six exact-commit release checks remain mandatory, plus signed archive, PCC entitlement and Apple acceptance verification. Branch creation must not initiate TestFlight upload. New TestFlight authorization is separate.
- PCC is optional and explicitly selected per eligible Coach request. No health history, personal exercise names, chat transcripts, raw location or partner data goes to PCC. The model only selects among locally validated official-catalog recipes. Default planning and live workouts stay local/rule-based, preserving all existing privacy, consent and single workout ownership checks.
- Confirm availability and actual signed-device PCC calls; simulated tests cannot establish service availability. Do not claim Apple provisioning or upload succeeded before verified evidence.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-13 — 3.2.4)

- Current active development: `release/v3.2.4` (build 164). All new source, fixes, tests and workflow changes belong exclusively to this branch. This section supersedes historical active-version instructions below.
- Freeze 3.2.3 build 163 at `a3f26717ae238e77f28b0ace134ba88413a8d44a`, the exact source uploaded by successful TestFlight run 49149695268. Preserve `release/v3.2.3`, `locked/v3.2.3`, and `backup/v3.2.3-locked-before-v3.2.4` unchanged. Freeze is by repository policy and independent Git refs, not administrator-enforced branch protection.
- 3.2.3 was an explicitly authorized one-time internal-only upload without the six acceptance gates. Archive, signing, internal-only validation and upload succeeded; do not claim all acceptance tests passed. Restore all six exact-commit CI gates, optimized iPhone/iPad checks, archive verification, signing, and fresh explicit authorization for any 3.2.4 TestFlight upload. Creating the branch must not initiate an upload.
- Preserve approved 3.2.3 app behavior and all prior locked baselines. No merge from divergent main or older releases. Routine CI may run independently.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-13 — 3.2.3)

- Current active development: `release/v3.2.3` (build 163). All new source, fixes, tests and workflow changes belong exclusively to this branch. This section supersedes historical active-version instructions below.
- Freeze 3.2.2 build 162 at `c983d0a33c3e6bcd5ae0a48a4e780ce36e77efcb`, the exact user-approved source uploaded by successful TestFlight run 49129931074. Preserve `release/v3.2.2`, `locked/v3.2.2`, and `backup/v3.2.2-locked-before-v3.2.3` unchanged. Freeze is by repository policy and independent Git refs, not administrator-enforced branch protection.
- 3.2.2 was an explicitly authorized one-time internal-only upload without the six acceptance gates. Archive, signing, internal-only validation and upload succeeded; do not claim all acceptance tests passed. Restore all six exact-commit CI gates, optimized iPhone/iPad checks, archive verification, signing, and fresh explicit authorization for any 3.2.3 TestFlight upload. Creating the branch must not initiate an upload.
- Preserve the approved 3.2.2 app behavior and all prior locked baselines. No merge from divergent main or older releases. Routine CI may run independently.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-13 — 3.2.2)

- Current active development: `release/v3.2.2` (build 162). All new source, fixes, tests and workflow changes belong exclusively to this branch. This section supersedes historical active-version instructions below.
- Freeze 3.2.1 build 161 at `4c590ef15661d1e0938b2595f818593ea0087139`, the exact user-approved source uploaded by successful TestFlight run 49091300405. Preserve `release/v3.2.1`, `locked/v3.2.1`, and `backup/v3.2.1-locked-before-v3.2.2` unchanged. Freeze is by repository policy and independent Git refs, not administrator-enforced branch protection.
- 3.2.1 was an explicitly authorized one-time internal-only upload without the six acceptance gates. Archive, signing, internal-only validation and upload succeeded; do not claim that all acceptance tests passed. The exception does not carry over to 3.2.2. All six exact-commit CI gates, optimized iPad and iPhone checks, signed archive validation and fresh explicit authorization are required for any 3.2.2 TestFlight upload. Creating the branch must not initiate an upload.
- Preserve approved 3.2.1 behavior, shared workout engine, single recording ownership, account-scoped data and privacy. Routine CI may run. No merge from divergent main or older releases.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-07 — 3.1.8)

- Current active development: `release/v3.1.8` (build 158). User explicitly rejected 3.1.7 and requested a clean restart from 3.1.6. The sole source parent is `2577b37bd7b7e7b0c9cd2fb8f5b0d13e2401c106`, the exact 3.1.6 application snapshot. Do not merge, cherry-pick, or automatically reapply 3.1.7 changes.
- Preserve `release/v3.1.6` and `release/v3.1.7` unchanged as historical references. All new work belongs exclusively to 3.1.8.
- No TestFlight upload without fresh explicit user authorization. Do not inherit prior one-time exceptions. Keep all six exact-commit CI gates, release archive and signing validation, account isolation and the universal workout engine with single recording ownership. Branch creation must not initiate a TestFlight upload.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-06 — 3.1.6)

- Current active development: `release/v3.1.6` (build 156). All new code, tests, fixes and workflows belong exclusively here. This section supersedes historical active-version guidance below.
- Freeze 3.1.5 build 155 at `4e18247b08ac8e8152d9da3666027ac9dd6885eb`, preserved unchanged in `release/v3.1.5`, `locked/v3.1.5`, and `backup/v3.1.5-locked-before-v3.1.6`. TestFlight run 47637628022 and its App Store Connect upload step succeeded for the explicitly authorized single internal-only upload. The iPad CI gate failed; other full CI checks were not all complete at branch cut. Apple processing and tester availability are separate. Do not move or modify these frozen refs. The freeze is repository policy and independent preservation refs, not administrator-enforced GitHub branch protection.
- The one-time 3.1.5 CI-wait exception is not inherited by 3.1.6. Require all six exact-commit CI workflows, optimized iPad 11/13-inch smoke evidence, signed archive validation and explicit fresh authorization before any 3.1.6 TestFlight upload. Retain account privacy and unified workout ownership.
- The iPad safe-startup regression remains a priority to diagnose on 3.1.6; do not change frozen 3.1.5.

---

# ACTIVE ATHLTH DEVELOPMENT (2026-12-04 — 3.1.4)

- Current active development: `release/v3.1.4` (build 154). All new source, fixes, tests and workflow changes belong exclusively here.
- Freeze 3.1.3 build 153 at `4476e0b4e2fd93badc0bfa92f83b742a15832a0d` on `release/v3.1.3`, `locked/v3.1.3`, and `backup/v3.1.3-locked-before-v3.1.4`. TestFlight run 47345221434 completed successfully, including the App Store Connect upload step. User confirmed the build is OK. Never modify or move these refs. Freeze is by policy and preservation refs, not administrator-enforced branch protection.
- Preserve the unified workout engine, single recording owner, privacy, and the Explore performance changes. Routine CI may run. No 3.1.4 TestFlight upload without fresh explicit authorization.
- User requested a faster internal TestFlight workflow after the 3.1.3 test gate took over three hours. Design a separate internal-only release path with critical build/tests/signing/archive checks, comprehensive acceptance/performance tests in parallel, and strict full gates for public distribution. Do not carry forward one-time bypasses or silently weaken the public gate. The workflow change remains to be implemented and verified before the next authorized upload.

# ACTIVE ATHLTH DEVELOPMENT (2026-12-02 — 3.1.2)

- Current active development: `release/v3.1.2` (build 152). All new fixes, features and tests belong here.
- Freeze 3.1.0 build 150 at `de7860ecbcb94bf05f84cc36cad390c8a37d884b` on `release/v3.1.0`, `locked/v3.1.0-final` and `backup/v3.1.0-locked-before-v3.1.2`. TestFlight run 46764519953 verified successful App Store Connect upload, internal-only, with a user-authorized one-time exception for the sole UI process-ID failure in build run 46745691649 (3995 unit tests and 5 other UI tests passed; all four other acceptance workflows passed). Apple processing/tester availability is separate. Preserve earlier `locked/v3.1.0` and `backup/v3.1.0-locked-before-v3.1.1` as historical snapshots, not the final uploaded source.
- Freeze 3.1.1 build 151 at `cd085a612f7f294713919d003cd41858d8f0a636` on `release/v3.1.1`, `locked/v3.1.1` and `backup/v3.1.1-locked-before-v3.1.2`. Build, backend, hybrid/Watch and iPhone checks passed; iPad 11-inch smoke timed out in run 46714101158. No TestFlight upload for 3.1.1.
- Do not modify or move these frozen refs. Freeze is by repository policy and preservation refs, not administrator-enforced branch protection.
- 3.1.2 starts from 3.1.1 and incorporates the 3.1.0 APNs startup fix and its regression test; do not carry over the one-time TestFlight exception. All ordinary acceptance checks remain mandatory. Preserve shared iPhone/iPad/watchOS workout engine and single recording owner. No 3.1.2 TestFlight upload without fresh explicit authorization; configure and verify the release-specific strict upload gate when authorized.
- Routine CI validation is enabled for 3.1.2.

# ACTIVE ATHLTH DEVELOPMENT (2026-12-01 — 3.1.1)

- Current active development: `release/v3.1.1` (build 151). All new fixes, features and tests belong here.
- Freeze 3.1.0 build 150 at `60534e9cdc0905bbf571a1befd2ce087b2c2eaa9`, preserved in `release/v3.1.0`, `locked/v3.1.0` and `backup/v3.1.0-locked-before-v3.1.1`. Do not modify or move these refs. Freeze is by policy and preservation refs, not administrator-enforced branch protection.
- Existing 3.1.0 TestFlight run 46697457512 was in progress at the transition; verify upload success and Apple processing separately. Do not interrupt its same-commit checks.
- Preserve existing release gates, shared iPhone/iPad/watchOS workout engine and single recording owner. Routine CI may run. No 3.1.1 TestFlight upload without fresh explicit authorization; configure and verify the release-specific upload gate when authorized.

# ACTIVE ATHLTH DEVELOPMENT (2026-12-01 — 3.1.0)

- Current active development: `release/v3.1.0` (build 150). All new work belongs here.
- Freeze 3.0.9 build 149 at `c614c2adf5abfb9276ea677f6bf4cc6a129e80a9`, preserved in `release/v3.0.9`, `locked/v3.0.9`, and `backup/v3.0.9-locked-before-v3.1.0`. Never modify or move these refs. Freeze is by policy and preservation refs, not administrator-enforced protection.
- TestFlight run 46558291571 succeeded; Apple processing and tester availability are separate. Preserve all release gates, shared workout engine and single recording owner. No 3.1.0 TestFlight upload without new explicit authorization.

# ACTIVE ATHLTH DEVELOPMENT (2026-11-29 — 3.0.9)

- Current active development: `release/v3.0.9` (build 149). All new work belongs here.
- Freeze 3.0.8 build 148 at `cb3be2bef2c230017bd9561e3934fdc8da9e0a30`, preserved in `release/v3.0.8`, `locked/v3.0.8`, and `backup/v3.0.8-locked-before-v3.0.9`. Do not move or modify these refs. Freeze is by policy and preservation refs, not administrator-enforced protection.
- Existing 3.0.8 TestFlight retry may finish; upload is not yet verified. Preserve all release gates. No 3.0.9 TestFlight upload without new explicit authorization. Preserve shared workout engine and single recording owner.

# ACTIVE ATHLTH DEVELOPMENT (2026-11-25 — 3.0.3)

- **CURRENT ACTIVE DEVELOPMENT: `release/v3.0.3` (build 143).** All new code, fixes, tests and workflows belong directly on this branch. This section supersedes older active-version guidance below.
- **VERSION 3.0.2 (build 142) SOURCE FROZEN:** Exact source snapshot `9ee67fd9f48170125de32d69386f833cd8ea57e6`. Preserved in `release/v3.0.2`, `locked/v3.0.2`, and `backup/v3.0.2-locked-before-v3.0.3`. Do not modify or move these refs. Freeze is by independent preserved refs and project policy, not administrator-enforced branch protection.
- **RELEASE SAFETY:** Preserve the 3.0.2 CI and release gates, shared iPhone/iPad/watchOS workout engine and single recording owner. Routine builds and tests may run; do not trigger a 3.0.3 TestFlight upload without new explicit user authorization. Verify CI and App Store Connect acceptance separately before claiming release success.

# ACTIVE ATHLTH DEVELOPMENT (2026-11-22 — 2.2.8)

- **CURRENT ACTIVE DEVELOPMENT: `release/v2.2.8` (build 137).** All new code, tests, fixes and workflows belong directly on this branch, not the frozen 2.2.7 branch or a parallel feature branch. This section supersedes historical active-version instructions below.
- **VERSION 2.2.7 (build 135) SOURCE FROZEN:** Exact source snapshot `88555b016d6cfe6beee1a129141ea5feab0cbd06`. Preserved in `locked/v2.2.7` and `backup/v2.2.7-locked-before-v2.2.8-20261122`. Do not modify or move these preservation refs or `release/v2.2.7`. Branch protection is not administrator-enforced; freezing is by preserved refs and policy.
- **RELEASE SAFETY (2026-11-23):** The user explicitly authorized an ATHLTH 2.2.8 build 137 TestFlight upload and retries on the active `release/v2.2.8` branch. Require successful same-commit iPhone/iPad/watchOS build checks, Train/Hybrid tests, backend regression checks and iPad compatibility before signing and upload; preserve the latest branch SHA in the TestFlight guard. Verify App Store Connect acceptance separately from GitHub workflow success. Never modify frozen 2.2.7 refs.
- **UNIFIED WORKOUT ENGINE:** Preserve the single recording owner and established PhoneWorkout/StrengthWorkoutLog persistence; do not duplicate HealthKit recordings or lose workouts. Read `docs/athlth-unified-workout-engine.md` before changing training flows.

# ACTIVE ATHLTH DEVELOPMENT (2026-11-20 — 2.2.6)

- **CURRENT ACTIVE DEVELOPMENT: `release/v2.2.6` (build 134)**. Supersedes older active-branch instructions below. All new code, tests and workflows belong directly on this release branch, never on a parallel feature branch or frozen release.
- **VERSION 2.2.5 (build 133) SOURCE FROZEN:** Exact snapshot `bc23640f389fcf3d7cdb558a78fb6fcaefca1ac5`. Preserved as `locked/v2.2.5` and `backup/v2.2.5-locked-before-v2.2.6-20261120`. Do not move 2.2.5 branches. Authorized 2.2.5 TestFlight upload was in progress at the branch cut; do not claim uploaded/processed until the workflow proves it. The preceding source commit `fcc832a4e2cbe3297eea6a8bacb8438aa3bbb525` passed full same-commit Build, hybrid/watchOS XCTest, backend, iPhone/iPad compatibility and independent iPad 11/13-inch checks and artifacts.
- **ONE WORKOUT RECORDING OWNER:** Preserve the unified workout engine's Phase 1–8 progress, PhoneWorkout and StrengthWorkoutLog histories, single recording arbiter, Watch HealthKit state proofs and fail-closed recovery. No shadow workouts, simultaneous HealthKit capture, or destructive migrations. Read `docs/athlth-unified-workout-engine.md` before edits.
- **RELEASE RULE:** Require full same-commit Build ATHLTH, Train/Hybrid XCTest plus watchOS, backend regressions, iPhone and iPad compatibility and both 11/13-inch screenshot artifacts. Physical iPhone/iPad/Watch GPS, HealthKit, Spotify and Audio Coach remain unverified. Version **2.2.6** has no TestFlight authorization; request new explicit consent before upload. The 2.2.5 permission is not transferable.
- The lock uses independent preserved Git refs and repository policy, not yet administrator-enforced branch protection.

# ACTIVE ATHLTH DEVELOPMENT (2026-11-18 — 2.2.5)

- **CURRENT ACTIVE DEVELOPMENT: `release/v2.2.5`**. This instruction supersedes older 2.2.x active-branch instructions below. Make all changes directly on this release branch; do not open a parallel feature branch. Preserve previously frozen versions.
- **UNIFIED WORKOUT ENGINE (2.2.5):** Phases 1–3 share the session projection, date clock, recording arbiter and common bottom dock while retaining the existing authoritative PhoneWorkout/StrengthWorkoutLog stores. Phase 4 code now includes iPad-to-iPhone/Watch relay identity, Watch-side active and terminal HealthKit proof, durable minimal reconnect receipts, explicit account-scoped iPhone run/walk/strength checkpoint correlation, and fail-closed recovery after interrupted starts. Phase 4 is NOT release-approved until the SAME commit passes iOS/watchOS/iPad build, targeted XCTest/backend/compatibility CI and a real iPhone+iPad+Watch HealthKit test. Read docs/athlth-unified-workout-engine.md. Never infer a successful HealthKit start from a merely queued command; do not replay an uncertain start or upload to TestFlight without new explicit authorization.
- **NO PARALLEL RECORDING:** PhoneWorkout and StrengthWorkoutLog remain authoritative for their existing recordings and history until a tested migration can replace them; never add a shadow workout, duplicate HealthKit capture, or destructive migration. Delete superseded view/control logic in the phase that replaces it, after its replacement passes tests.
- **No new TestFlight upload without explicit authorization**. Verify code and CI status before claiming a build is completed. Future phases require individual verification before progression.

# ACTIVE ATHLTH DEVELOPMENT (2026-11-16)

- **CURRENT ACTIVE VERSION: 2.2.3 (build 131)** on `release/v2.2.3`, created from the exact verified ATHLTH 2.2.2 TestFlight source `f1b94ac9ae738888333e0aede33e5d3f5a1e2d31`. Make ALL new ATHLTH source, UI, tests and workflow changes only on `release/v2.2.3`; older versions must remain unchanged.
- **VERSION 2.2.2 (build 130) IS FROZEN** at `f1b94ac9ae738888333e0aede33e5d3f5a1e2d31`. Preservation refs: `locked/v2.2.2` and `backup/v2.2.2-locked-before-v2.2.3-20261116`. Same-commit GitHub Actions successes: TestFlight upload `43872258344`, Build ATHLTH `43872258418`, backend regressions `43872258357`, Train/Hybrid XCTest `43872258402`. Upload is verified; separate Apple processing/tester availability cannot be inferred from CI success. Never modify `release/v2.2.2` or its preservation refs.
- **VERSION TRANSITION:** This 2.2.3 section supersedes historical active-version instructions below. Preserve all approved 2.2.2 exercise-library identities, canonical training plans, premium route details, map editing, Basic Quick Train routing, Audio Coach and iPhone/iPad/Watch behavior. Do not trigger a new 2.2.3 TestFlight release without explicit user authorization. Routine build, backend, and simulator test workflows may run.
- **Freeze enforcement:** preserved Git refs and project policy record the immutable release. Repository administrator branch protection is separate and has not been configured through this transition.

# ACTIVE ATHLTH DEVELOPMENT (2026-11-15)

- **CURRENT ACTIVE VERSION: 2.2.2 (build 130)** on `release/v2.2.2`, created from exact verified 2.2.1 TestFlight source `7e9c26532032f24d12c1d2d84d935406f67248b9`. Make ALL new ATHLTH source, UI, tests and workflow changes only on `release/v2.2.2`; older versions remain immutable.
- **VERSION 2.2.1 (build 129) IS FROZEN** at `7e9c26532032f24d12c1d2d84d935406f67248b9`. Preservation refs: `locked/v2.2.1` and `backup/v2.2.1-locked-before-v2.2.2-20261115`. Same-commit GitHub Actions successes: TestFlight upload run `43675965773`, Build ATHLTH `43675965749`, backend regressions `43675965717`, Train/Hybrid XCTest `43675965729`. This confirms the GitHub upload to App Store Connect; Apple processing and tester availability require separate verification. Never modify `release/v2.2.1`, its locked ref, or backup branch.
- **VERSION TRANSITION:** This 2.2.2 section supersedes the historical active-2.2.1 and earlier guidance below. Preserve the shared iPhone/iPad/Watch planning, workout, Coach and HealthKit engines and every approved 2.2.1 behavior. Do not upload 2.2.2 to TestFlight without a NEW explicit user request. Keep 2.2.2 in development, and run routine test/build workflows.
- **Freeze enforcement:** immutable preservation is guaranteed by policy and independent Git refs; repository admin branch protection is separate and is not configured by this transition.

# ACTIVE ATHLTH DEVELOPMENT (2026-11-14)

- **CURRENT ACTIVE VERSION: 2.2.1 (build 129)** on `release/v2.2.1`. This section supersedes previous guidance naming 2.2.0 or older as active. Make all new 2.2.1 code, UI, tests and workflow changes on this branch; do not change older release branches.
- **Do not upload to TestFlight** without an explicit new request. Regular build and simulator regression workflows may run on this branch.
- Explore map changes use bounded, cached public route snapshots, geometry-preserving display sampling, viewport culling and clustering at broad zoom. Never simplify the canonical saved route or disclose private/account-owned route data in the public trail disk cache.

# Shared iPhone / iPad product rule (2.2.0)

Use the existing shared plan, goal and workout engines and the same persisted data on iPhone and iPad. iPad may add previews, inspectors and editing controls to use its larger screen, with adaptive narrow-window fallbacks. Day and week planning are views of the same draft. Never reset or erase entered plan/workout/goal data on Back, layout changes, resizing or backgrounding. Keep recoverable drafts local and account-scoped; replacing an active plan requires one explicit acknowledged choice. Use warm gold for plan actions.

# ATHLTH development baseline

- **CURRENT ACTIVE VERSION: 2.2.0 (build 128)** on `release/v2.2.0`, created 2026-11-13 from the exact verified 2.1.9 release commit `8b05eadc5aa728b471df50867995878127481268`. Develop and test all new features, fixes and UI changes only on `release/v2.2.0`. **Do not upload 2.2.0 to TestFlight without a new explicit user request.**
- **VERSION 2.1.9 (build 127) IS FROZEN** at `8b05eadc5aa728b471df50867995878127481268`. Preservation refs: `locked/v2.1.9` and `backup/v2.1.9-locked-before-v2.2.0-20261113`. Same-commit GitHub Actions: iOS Build ATHLTH `43464390980`, backend regressions `43464390913`, TestFlight upload `43464391402` all succeeded on 2026-11-13. This confirms GitHub's upload step; it does not independently confirm subsequent Apple processing or tester availability. Never modify `release/v2.1.9` or either preservation ref.
- **Release transition:** This 2.2.0 section supersedes historical active-version guidance below. Preserve the shared iPhone/iPad training engine, plan editor, Watch sync, offline data and 2.1.9's privacy-first, opt-in iPad live-workout consent behavior.
- **Freeze enforcement:** Frozen branches are preserved by separate Git refs and project policy, not GitHub branch protection. Admin-enforced protection requires separate administrative access.

- **HISTORICAL VERSION: 2.1.8 (build 126)** on `release/v2.1.8`. Superseded by the 2.2.0 active-development baseline above.
- **VERSION 2.1.7 (build 125) IS FROZEN** at commit `3d42ccf38c62a919bb420bdc0f5699538db1dc5a`. Preservation refs: `locked/v2.1.7` and `backup/v2.1.7-locked-before-v2.1.8-20261111`. Same-commit iOS Build ATHLTH workflow `42913510211`, backend regressions `42913510531` and TestFlight upload `42913511036` all succeeded on 2026-11-11 (Europe/Oslo); GitHub confirmed App Store Connect upload, not subsequent Apple processing. Never modify `release/v2.1.7`, its locked branch, or its backup. Freezing is by preserved refs and developer policy, not enforced GitHub branch protection.
- **Release transition rule:** This 2.1.8 section supersedes historical active-version instructions below, including references to 2.1.6 and 2.1.3. Continue using the existing shared iPhone/iPad plan and workout engines rather than duplicating them. The new iPad Plan Studio visual produced in chat was a proposal, not implemented source in build 125; any UI work must be separately implemented and tested in 2.1.8.

- **Current active development version: 2.1.6 (build 124)** on `release/v2.1.6`, created 2026-11-09 directly from the verified 2.1.5 release commit `4382831c698592f31896959747fc78e43bc223d1`. All new features, fixes, tests and documentation updates belong on `release/v2.1.6`. **Do not upload version 2.1.6 to TestFlight without a new explicit user request.**
- **Version 2.1.5 (build 123) is frozen for further development** at `4382831c698592f31896959747fc78e43bc223d1`. Preservation refs: `locked/v2.1.5` and `backup/v2.1.5-locked-before-v2.1.6-20261109`. Same-commit Build ATHLTH run `42663553254`, backend regressions `42663553386`, Train/Hybrid XCTest `42663553421`, and GitHub TestFlight upload `42663553198` succeeded on 2026-11-09; the upload step to App Store Connect completed successfully. GitHub cannot independently confirm subsequent Apple processing or tester availability. **Do not modify `release/v2.1.5`, `locked/v2.1.5`, or its backup ref.** Retain the frozen commit even if development on 2.1.6 uncovers new issues; fix those in 2.1.6. Release protection is a repository policy/preservation reference, not a GitHub enforced branch rule unless an administrator separately configures branch protection.
- The older 2.1.3 active-version guidance below is historical; this 2.1.6 section supersedes it. Preserve the shared iPhone/iPad editor, Watch companion, offline library, versioned storage, and already-approved 2.1.5 behavior.

- **Current active development version: 2.1.3 (build 121)** on `release/v2.1.3`, created on 2026-11-04 from the verified 2.1.2 release snapshot. Keep all new features and fixes on this branch. **Do not upload to TestFlight without a new explicit user request.**
- **Version 2.1.2 (build 120) is frozen** at commit `4b354992c0cb05cdf663f404491a1774bacd5e9e`. Preservation refs: `locked/v2.1.2` and `backup/v2.1.2-locked-before-v2.1.3-20261104`. Same-commit Build ATHLTH, backend regressions, Train/Hybrid XCTest, and TestFlight upload run `41907757515` succeeded on 2026-11-04. GitHub reports successful upload; this does not independently establish App Store Connect processing or tester availability. Do not modify `release/v2.1.2` or its preservation refs.
- **iPhone / iPad plan-editor parity (2.1.3):** All structured workout building, interval/phase editing, draft restoration, exercise selection, validation, saving and plan construction must remain in the **shared** `ATHLTHTrainingPlanBuilderFlow`, `WorkoutTemplateBuilderView`, `ATHLTHPlannedWorkoutStudioView` and `AppSessionStore` paths. Add new features to these shared components first; do not fork a second iPad workout-builder engine. The iPad-only `ATHLTHStudioPlanCanvasView` and `ATHLTHStudioTrainWorkspaceView` own presentation, week navigation and responsive layout only. `athlthStudioFullscreenEditing` is true on iPad Studio; false by default on iPhone. Full-screen plan/workout construction must retain a reliable back/close path, draft recovery, and the existing save callbacks. Verify both iPhone and iPad when changing shared builders, plus narrow iPad multitasking widths. No TestFlight upload for 2.1.3 without explicit permission.
- **Adaptive iPad Plan Studio (2.1.3):** The Studio root uses a compact icon rail on the Plan Studio tab. New-plan editing (`ATHLTHTrainingPlanBuilderFlow`) and existing-plan editing (`ATHLTHStudioPlanCanvasView`) both use `ATHLTHStudioAdaptiveWorkspace` around the same shared iPhone workout editors. Default is a split with the workout editor taking roughly two-thirds of the usable width; users can drag the divider, which remembers their width, and toggle Focus Mode without leaving the plan. At narrow Stage Manager widths the editor occupies the workspace and a control toggles the plan. Never re-introduce a modal/full-screen *workout editor* for these Studio paths or fork the workout engine to implement a tablet feature. Preserve draft recovery and plan-version checks; do not silently switch an unsaved editor to a different week/day. Keep the shared iPhone experience unchanged and always run both platform builds.
- Historical entries below document older version baselines only; the 2.1.3 instructions above supersede earlier active-version declarations.

- Active development version: **2.0.8** on `release/v2.0.8` (2026-11-02; build 116), branched from the frozen 2.0.7 source commit `679065f5dec6c06c194368b1cb38e44a497d397b`. All new work belongs on `release/v2.0.8`; TestFlight upload requires a fresh explicit user request.
- Version **2.0.7** (build 115) is frozen for further development at `679065f5dec6c06c194368b1cb38e44a497d397b`. Snapshot branches: `locked/v2.0.7` and `backup/v2.0.7-locked-before-v2.0.8-20261102`. Same-commit iOS build, backend regressions, hybrid XCTest and GitHub TestFlight upload workflow run **41404736450** succeeded on 2026-11-02. GitHub upload success does not independently confirm Apple processing or tester availability. Do not modify `release/v2.0.7` or the preservation branches.
- Version **2.0.6** (build 114) is a previous release and must remain unchanged. Preservation branches: `locked/v2.0.6` and `backup/v2.0.6-locked-before-v2.0.7-20261101`.
- Version **2.0.5** (build 113) is locked for further development at frozen source commit `e1259c20c39f516aade512cf81d15d0f963f6fae`. Preservation branch: `backup/v2.0.5-locked-before-v2.0.6-20261031`. Same-commit iOS build and backend regressions succeeded; GitHub TestFlight upload run 41204674126 succeeded on 2026-10-31. GitHub upload success does not independently confirm Apple's processing or tester availability. Keep `release/v2.0.5` and its preservation branch unchanged.
- Version **2.0.4** (build 112) is locked for further development at frozen source commit `a84debad5bda92371acd4abef67dccc36cf031f8`. Preservation branch: `backup/v2.0.4-locked-before-v2.0.5-20261030`. Same-commit iOS archive, backend regressions and hybrid XCTest succeeded; GitHub TestFlight upload run 41046127165 succeeded on attempt 2 on 2026-10-30. GitHub upload success does not independently confirm Apple's processing or tester availability. Keep `release/v2.0.4` and its preservation branch unchanged.
- Version **2.0.3** (build 111) is locked for further development at frozen source commit `f9047306b951ab204fb43a38e3c9d86255710a05`. Preservation branch: `backup/v2.0.3-locked-before-v2.0.4-20261028`. Same-commit iOS build, backend regressions, hybrid XCTest, and GitHub TestFlight upload workflow succeeded on 2026-10-28 (upload run 40698865475). GitHub upload success does not independently confirm Apple's processing or tester availability. Keep `release/v2.0.3` and its preservation branch unchanged.
- Version **2.0.2** (build 110) is locked for further development at source commit `1b2fd6ce62a0f2b783c9c1f38d26b13e2e5d80d6`. Preservation branch: `backup/v2.0.2-locked-before-v2.0.4-20261028`. The last same-commit build and TestFlight workflow runs were not successful (runs 40680932176 and 40680932147); do not claim that this specific frozen source was uploaded. Keep `release/v2.0.2` and its preservation branch unchanged.

- Version **1.9.9** (build 107) was a previous development baseline; it is not the current branch.
- Version **1.9.8** is locked for further development. Frozen source commit: `23455b858b36c1f78caa14294d2e704a78fa047d` (build 106). Preservation branch: `backup/v1.9.8-locked-before-v1.9.9-20261027`. A prior commit `22dc17136c7f5f89c91a119a126a9f0f26a2a998` passed same-commit iOS build, backend regressions and TestFlight upload workflow on 2026-10-27 (run 40509638812). The frozen source also includes subsequent documentation and project-skill commits; it has not itself been uploaded to TestFlight. Preserve `release/v1.9.8` and the backup branch unchanged. Do not develop on them.
- Version **1.9.7** is locked for new development at commit `57d7c49d912f2b8d0764489eeae5be91dde90f44` (build 105). Preservation branch: `backup/v1.9.7-locked-before-v1.9.8-20261027`. Do not use `release/v1.9.7` as the active baseline; it contains post-lock divergent work.
- Version **1.9.6** is locked for new development. Preservation branch: `backup/v1.9.6-locked-before-v1.9.7-20261026`. Keep `release/v1.9.6` unchanged.
- Version **1.9.5** is locked. Frozen commit: `40e1255a28c86dccba5388770a559932b5fef9b9` (build 103). Preservation branch: `backup/v1.9.5-locked-before-v1.9.6-20261026`. Same-commit build, backend regressions and TestFlight upload workflow succeeded on 2026-10-26 (run 40361490944). Apple's processing and tester availability are not independently verified. Keep `release/v1.9.5` unchanged.

- Version **1.9.3** is locked for further development. Frozen source commit: `843c144c6f7ee8ed1b9e3e998c15f63d721e3640` (build 101). Preservation branch: `backup/v1.9.3-locked-before-v1.9.4-20261025`. Same-commit iOS build, backend regressions and TestFlight upload succeeded on 2026-10-25 (workflow run 40238299290). The GitHub upload success does not confirm Apple's subsequent processing or tester availability. Keep `release/v1.9.3` unchanged.
- Version **1.9.0** is locked for new development. Frozen source commit: `d55b0725ccb92a7f9258315cb8dd6b5763beb38a` (build 97). Preservation branch: `backup/v1.9.0-locked-before-v1.9.1-20261024`. Keep `release/v1.9.0` unchanged so its iPhone test and any ongoing App Store Connect processing are unaffected.
- Version **1.8.9** is locked for new development. Frozen commit: `0feaa62d350bd4e60975d6cad00a3ea210d818aa` (build 96; same-commit iOS build, backend regressions and GitHub TestFlight upload succeeded on 2026-10-23, workflow run 39859035246). Preservation branch: `backup/v1.8.9-locked-before-v1.9.0-20261023`. Keep `release/v1.8.9` unchanged.
- Version **1.8.8** is locked for new development. Preservation branch: `backup/v1.8.8-locked-before-v1.8.9-20261022`. Keep `release/v1.8.8` unchanged.
- Version **1.8.5** is locked for further development. Frozen commit: `ecba7a4cc807b18a3188d481b63e9fb5d6d47a0d` (build 92; same-commit iOS build and backend regressions succeeded, GitHub TestFlight upload workflow run 39401632592 succeeded on attempt 3 on 2026-10-20). Preservation branch: `backup/v1.8.5-locked-before-v1.8.6-20261020`. Keep `release/v1.8.5` unchanged.
- Version **1.8.4** is locked for further development. Preservation branch: `backup/v1.8.4-locked-before-v1.8.5-20261019`. Keep `release/v1.8.4` unchanged.
- Version **1.8.3** is locked for further development. Preservation branch: `backup/v1.8.3-locked-before-v1.8.4-20261019`. Keep `release/v1.8.3` unchanged.
- Version **1.8.2** is locked. Frozen commit: `37bd5364849e79d06068e5e2adeedfe39f986373` (build 88; Xcode build, backend regressions, and TestFlight upload succeeded on 2026-10-18). Preservation branch: `backup/v1.8.2-locked-before-v1.8.3-20261018`. Keep `release/v1.8.2` unchanged.
- Version **1.8.1** is locked for new development. Preservation branch: `backup/v1.8.1-locked-before-v1.8.2-20261018`. Keep `release/v1.8.1` unchanged.
- Version **1.8.0** is locked for new development. Frozen commit: `092e0bb59ada330cd7753b5033c4887e58a07b52` (build 86; Xcode build, backend regressions, and TestFlight upload succeeded 2026-10-18). Preservation branch: `backup/v1.8.0-locked-before-v1.8.1-20261018`. Keep `release/v1.8.0` unchanged.
- Version **1.7.9** is locked for new development. Preservation branch: `backup/v1.7.9-locked-before-v1.8.0-20261018`.
- Version **1.7.8** is locked for new development. Frozen commit: `e6161e55a5b6b91977b3cefddb41d123fa23e87a` (build 84; iOS build, backend regressions and TestFlight upload succeeded on 2026-10-17). Preservation branch: `backup/v1.7.8-locked-before-v1.7.9-20261017`.
- Version **1.7.7** is locked for new development. Frozen commit: `914c1a4e34693a89455c997decf18339f7c7b2a4` (build 83; Xcode build, backend regressions, and TestFlight upload succeeded). Preservation branch: `backup/v1.7.7-locked-before-v1.7.8-20261016`.
- Version **1.7.6** is locked for new development. Preservation commit: `32969dfbd5f5ac359056b3eea84e8d551f130e65`. Preservation branch: `backup/v1.7.6-locked-before-v1.7.7-20261015`.
- Version 1.7.5 is locked for new development. Frozen commit: `183dc8c578a33d2c238d5b9ead026bf503c87d50` (build 81; TestFlight upload succeeded). Preservation branch: `backup/v1.7.5-locked-before-v1.7.6-20261014`.
- Version 1.7.4 is locked for new development. Frozen commit: `61038f37a11a69cb9e4163d85fb24a82514b0a85` (build 80; TestFlight upload succeeded). Preservation branch: `backup/v1.7.4-locked-before-v1.7.5-20261014`.
- Version 1.7.3 is locked for new development. Frozen commit: `f551ffb02fa78e6b370a7a40288092b3f70e9106` (build 79). Preservation branch: `backup/v1.7.3-locked-before-v1.7.4-20261012`.
- Versions 1.7.2 and 1.7.1 are locked; preservation branches: `backup/v1.7.2-locked-before-v1.7.3-20261011` and `backup/v1.7.1-locked-before-v1.7.2-20261011`.
- Version 1.7.0 is locked and must not receive further development changes. Frozen commit: `e001d3aa8300e1e4309bd08b18ccfd856fe59ad3` (build 76; iOS build, backend regressions and TestFlight upload succeeded).
- Preservation branch: `backup/v1.7.0-locked-before-v1.7.1-20261010`.
- Version 1.6.9 is locked. Do not modify `release/v1.6.9` for new development.
- Frozen 1.6.9 commit: `cdc02dc313a20f8430cc96fb882b7fa2e09850d5` (build 75, published to TestFlight).
- Preservation branch: `backup/v1.6.9-locked-before-v1.7.0-20261009`.
- Version 1.6.8 is also locked. Frozen commit: `ae61b6643bb06ec542c71743ccdbef43b83a0a88` (build 74).
- Preservation branch: `backup/v1.6.8-locked-before-v1.6.9-20261008`.
- All previous released versions remain closed for new development.
- Make future fixes and design work only on the active release branch unless the user explicitly directs otherwise.
- Preserve existing Quick Train recording and launch engines (running, walking and strength) while improving training plans.
- Preserve working behavior; prefer incremental, reversible changes with fast launch, scrolling and rendering.
- TestFlight uploads require an explicit user request for the active build.
- SwiftUI development/reviews: use the project-pinned **SwiftUI Pro 2.0.0** skill in `.agents/skills/swiftui-pro/SKILL.md`, including the relevant `references/` files (not a web dependency). Upstream: `twostraws/SwiftUI-Agent-Skill` commit `1eac100257af9068d5f041c1a1540b1790233716` (MIT; see the skill's `LICENSE`). Apply suggestions only when compatible with ATHLTH's existing deployment targets, UX, architecture and explicit change scope; do not perform unrelated refactors.
- HealthKit, WorkoutKit, health-data permissions, background delivery, live workouts, planned workouts and iPhone/Watch workout coordination: use `.agents/skills/axiom-health/SKILL.md` and load only the relevant bundled references.
- watchOS app structure, Watch Connectivity, Always On, Smart Stack, complications, Digital Crown, background behavior and Watch diagnostics: use `.agents/skills/axiom-watchos/SKILL.md` together with `axiom-health` for workout-session lifecycle.
- App Intents, Siri, Shortcuts, Spotlight, widgets, Control Center and Apple Intelligence exposure: use `.agents/skills/app-intents/SKILL.md` and load only the references needed for the task.
- **Required ATHLTH skill workflow (2026-10-28):** For every SwiftUI/iOS feature or correction, read `.agents/skills/swiftui-pro/SKILL.md` and the relevant references before editing. For every HealthKit/WorkoutKit, fitness health-data, workout session or workout mirroring change, read `.agents/skills/axiom-health/SKILL.md` and relevant `skills/`. For any watchOS work, read `.agents/skills/axiom-watchos/SKILL.md` and relevant `skills/`. Both Health and watchOS skills apply to Watch workouts. Consult `.agents/skills/app-intents/SKILL.md` for Siri, Shortcuts, App Intents, widgets and related integrations. For relevant changes, describe which skill references were actually used and state build/test results; do not pretend unrun checks passed. See project issue #21 for checklist.
- Project-pinned skills are guidance, not authorization to broaden scope, add dependencies, deploy, or upload to TestFlight. Preserve ATHLTH deployment targets and verify version-specific API availability.

