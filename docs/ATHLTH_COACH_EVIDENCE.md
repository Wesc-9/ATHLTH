# ATHLTH Universal Coach — evidence and validation register

Policy version: 2026.12.v5. Scope: general exercise planning for adults, not diagnosis, injury rehabilitation, or medical clearance. Review by qualified exercise professionals is pending. The numeric defaults and penalty weights are conservative product heuristics, not thresholds proven by the cited research.

## Sources and implementation mapping

- ACSM, Resistance Training Prescription for Muscle Function, Hypertrophy, and Physical Performance in Healthy Adults (2026), https://pubmed.ncbi.nlm.nih.gov/41843416/ — strength and hypertrophy depend on prescription, volume and load. Goal-specific conservative sets/repetitions/rest defaults; no automatic kilogram increase without evidence.
- Currier et al., Resistance training prescription for muscle strength and hypertrophy in healthy adults (2023), https://pubmed.ncbi.nlm.nih.gov/37414459/ — higher loads for strength, multiple sets for hypertrophy. Differentiate experienced strength-oriented compound work from general and hypertrophy prescriptions; keep loading editable.
- Kassiano et al., Does Varying Resistance Exercises Promote Superior Muscle Hypertrophy and Strength Gains? (2022), https://pubmed.ncbi.nlm.nih.gov/35438660/ — systematic variation, avoid redundant/random rotation; prefer familiar exercises while avoiding near-day repetition. Small study base limits generalization.
- Olympiatoppen intensity scale, https://olt-skala.nif.no/ — intensity depends on activity and individual status. Recent recorded duration and explicit high-intensity markers guide ranking; no inferred maximum heart rate or fabricated pace. ATHLTH's existing five-zone system is not identical to OLT's eight-zone scale.
- Schumann et al., Compatibility of Concurrent Aerobic and Strength Training (2022), https://pubmed.ncbi.nlm.nih.gov/34757594/ — concurrent training generally compatible with hypertrophy/maximal strength, with possible explosive strength interference especially in same-session training. Keep activity quotas and discourage adjacent demanding sessions as a heuristic, not a universal recovery rule.

## Implemented shared boundaries

- ATHLTHUniversalCoachPolicy: reusable deterministic prescription/ranking/review helpers in the existing planning module, used by AIProgramService and CoachPlanAdaptationService.
- Existing library identity, equipment filters, exercise target validation, date protection and approval remain authoritative.
- ATHLTHCoachModeAllocation: normalized positive weights and integer quotas for any selected mode; category identity from shared workout timeline, not legacy WorkoutKind.
- Coach reads available history only with the established permission; no changes to HealthKit acquisition or Home.
- When limitations cannot be mapped to explicit exclusions, reject automatic generation rather than guess a clinical exercise.
- Mode types requiring structured sport/HIIT/circuit recipes are not invented as generic timers.

## Release gates not yet satisfied

- Independent exercise scientist/physiotherapist review, including contraindications and accessible alternatives.
- Structured movement taxonomy, joint/loading metadata, equipment substitutions and secondary muscle dose.
- Validated individual running progression and periodization, time/intensity load model, fatigue uncertainty, missed-session adaptation and sport-specific templates.
- End-to-end validation of per-muscle weekly volume, concurrent sessions and actual planned time; numerical targets in this policy are not universal bounds.
- Proposal-level reasons tied to actual decision evidence, comparison of alternatives, explicit user approval of adaptations.
- Integration of the shared service across Quick Train, Coach chat, competition and live workflows; avoid duplicate state or recording engines.
- Test fixtures for beginner/experienced profiles, all modes, empty library, missing history, exclusions, irregular calendars and multi-device state. Run simulator and real-device tests. No claim of clinical or professional validation before external review.

## v2 training methods

- Ramos-Campo et al. (2021), resistance circuit training systematic review and meta-analysis: https://pubmed.ncbi.nlm.nih.gov/33924785/ — supports potential improvements in strength and cardiorespiratory fitness. Native grouped circuit candidates with controlled effort and recoveries; the exact rounds/rest are product heuristics, not a proven optimal dose.
- HIIT vs continuous training meta-analysis (2026): https://pubmed.ncbi.nlm.nih.gov/41804294/ — protocols and individual goals matter. Do not use HIIT as a universal substitute for continuous training. EMOM, AMRAP and HIIT still need verified structured recipes and appropriate progression; no automatic all-out prescriptions.
- Strength allocation includes resistance circuits unless separately selected; ordinary long-rest strength is preferred for maximal strength. Group rounds are not multiplied by independent sets.

## v3 timed strength methods

- Acute functional fitness protocol comparison (2025), https://pubmed.ncbi.nlm.nih.gov/40007896/ — rest structure changes physiological stress; no claim that EMOM or AMRAP is universally superior. Conservative timed groups for recorded strength experience, controlled repetitions, preparation/cooldown, no all-out targets or invented kg. Specific clocks, experience thresholds and ranking scores are product heuristics.
- Drop-set meta-analysis (2026), https://pubmed.ncbi.nlm.nih.gov/41920484/ — time-efficient alternative with greater acute fatigue. Compatible authored recipes remain candidates; new drop-set construction requires verified load provenance.
- Native timed group clock checks, duration/serialization regression coverage and recovery-week reduction of group clocks/rounds. Practical execution and independent professional review remain release gates.

## v4 dropset evidence and candidate coverage

- Based on the v3 drop-set research, a two-stage accessory proposal is optional for hypertrophy and experienced users, only after two recent, successful, exact comparable sessions with recorded effort and load. Missing or ambiguous data blocks automatic weight selection. The 80%/60% fractions and half-kilogram downward rounding are conservative product heuristics; actual equipment steps must be confirmed. No failure target or weight increase is prescribed. Library ID, equipment and load-basis matching remain authoritative.
- Shortlisting preserves representatives of distinct methods as well as existing library recipes within its bounded candidate budget. No claim that advanced methods are superior to conventional strength training.

## v5 aerobic evidence and interval planning

- Damsted et al. systematic review (2018), https://pubmed.ncbi.nlm.nih.gov/30534459/; systematic review of running training parameters (2021), https://pmc.ncbi.nlm.nih.gov/articles/PMC9528699/ — no validated universal weekly 10% rule. The 2025 cohort study https://bjsm.bmj.com/content/59/17/1203 also highlights single-session distance relative to recent longest run. Use completed recent exposure as context, not a guaranteed safe progression threshold. Do not count future proposals as completed evidence.
- Own running recipes stay within recent recorded duration and requested time; conservative run/walk if evidence is absent, controlled faster intervals when recent exposure supports it. Recovery-week recipe duration is recalculated. Distance/long duration and demanding library candidates are penalized, not universally prohibited; explicit equipment and restriction checks remain necessary.
- Optional bike HIIT uses explicit stationary cycling equipment and recent cycling exposure, real timed warmup/efforts/active recoveries/cooldown; no max HR or invented pace. Protocol, effort and experience thresholds are conservative product heuristics. Actual clinical and device validation remains pending.

- The plan editor explicitly asks for stationary-bike access when HIIT is selected. Confirmation is scoped to the current Coach request and is not inferred from a generic gym selection.

## Adaptive plan review — guarded edits

- Shared deterministic adaptation policy: same-week moves to an empty later day without increasing the policy's adjacent-load score, or genuine shortening of a simple continuous time-based run/walk. No truncation of intervals, strength, distance or route workouts. No inference of missed training from absent history, no automatic catch-up, past sessions unchanged.
- Explicit approval rechecks plan version, account, recorded/completed/skipped/linked state and target availability. Current proposals support only these verified edits. Strength/load adaptation, cross-week missed-session compensation and independent validation remain open.

## v6 shared movement and chat integration

- The same coarse movement classifier now serves plan composition, Coach chat and unrestricted strength competition suggestions. Classification by name and primary muscles is heuristic, not a verified joint-load taxonomy. Competition-specific catalog and metric rules remain authoritative; personal history is not used for competitive selection.
- Chat's local workout factory reuses evidence-bounded running and strength prescriptions, checks estimated executable duration, and uses only consented history. It does not infer a weight increase or transmit additional health data. Quick Train, detailed biomechanical analysis and independent review remain open.

## Shared Quick Train editor entry

- The existing iPad workbench Coach sheet is now presented by the common workout editor on phone and tablet. Quick run/walk/strength entry shortcuts open the same editor and explicit Coach intake, not a separate recorder. Existing route and plan-linked start paths are preserved. Focus is limited by the current activity; running proposals inherit the editor environment. Consent-gated local evidence and duration estimates are shared with Coach chat. Existing draft restoration takes precedence over auto-opening the sheet. User reviews and inserts the recipe before normal device launch.

- Local single-workout factory (shared chat and Studio/Quick Train) supports explicit native circuit, superset, EMOM and AMRAP methods for full-body focus. It uses the same policy helpers, exercise IDs, movement coverage and time validator; EMOM/AMRAP require recorded experience. No automatic selection of dropset load in this path yet. Stored older intakes remain decodable via an optional method field.

## Standalone new-workout and plan intake

- The standalone AIProgramBuilder entry (including planning a single new calendar workout) uses the same exact mode quotas, goal/muscle focus, method preferences, consented aerobic and comparable strength history as guided planning. Single-workout intake selects one main mode; plan intake uses multiple modes with normalized shares. Actual generator errors are surfaced, and the existing preview/edit/explicit calendar handoff stays authoritative. Method selection is a ranking preference rather than a guaranteed prescription; unsupported modes may require compatible library recipes. No changes to Home health refresh.

- Dated completed strength evidence is projected by the shared policy for both standalone and guided planning, excluding duplicate/future logs and exercises without completed training-load sets. Advanced Insights now uses a shared descriptive review-signal classifier. Existing volume/intensity review thresholds are UI heuristics only, not individual fatigue/risk cutoffs or automatic progression prescriptions. No changes to HealthKit refresh or Home cards.

## Completed strength review

- Read-only local result review uses recorded working sets, explicit rep/time/load/resistance targets, unknown values, audited omissions and recorded high effort. Historical reviews compare only with earlier completed comparable sessions; no automatic progression or invented increment. Latest skipped/ambiguous prescriptions veto stale progression signals; load suggestions are bounded to eight weeks and exclude cancelled/shared/rest sessions. The own-workout detail uses this analysis only with the existing Coach History opt-in; no additional Home refresh or remote request is added. Running post-session review, wider method-specific progression and device validation remain open.

## Completed running review

- The own recorded run detail can now use an opt-in local comparison against the preceding 28 days of earlier same-environment recordings. Duplicate IDs, future and overlapping workouts, missing environment and invalid values are excluded from comparison. Time and distance are descriptive exposure, not pace-adjusted fitness, fatigue, readiness or injury risk; no automatic edits. This path avoids a remote Coach request when local review is available. No additional HealthKit query or Home refresh.

## Shared completed-run comparison in planning

- If the latest recorded run in the last 48 hours exceeds earlier duration or distance and at least two earlier same-environment observations exist, newly composed running recipes use the earlier duration ceiling and omit faster intervals; higher-effort library candidates receive a ranking penalty. This is a conservative product heuristic, not a proven recovery window, clinical threshold, or guarantee of safety. The 48-hour window does not mean the athlete is recovered after it expires. No extra health refresh or automatic plan change. Library candidate ranking remains advisory.

## Plan-wide final checks and periodization

- Actual date slots (not the requested maximum frequency multiplied by weeks) drive mode deficits. Only modes with a positive remaining quota require candidates; output count, generated quotas and actual executable recipes are rechecked. Fixed duration is a ceiling based on timeline estimates, not a guarantee of actual workout time. Native numeric/group validation rejects malformed targets. Ranking now includes lower-weight overlap of secondary muscles, without assuming muscle activation or joint stress. Multiweek Coach-authored strength recipes have a lower-volume foundation week and lighter fourth weeks; library recipes remain unchanged and no automatic weight increase is inferred. These are conservative phase heuristics, not individualized long-term periodization. Guided review exposes actual method and muscle metadata; professional and device validation remain pending.

- Explicit lighter-volume requests can now reduce actual traditional strength working sets, with unchanged loads and rest, exact recomputed estimate, and the same approval-time revalidation as shorter runs. Grouped and individually prescribed sets are deliberately excluded. A shared rationale disclosure in guided and standalone previews includes the actual source, quota contribution and textual goal match when applicable; it does not assert clinical benefit or invent training measurements. Full long-term adaptation and cross-entry-point intake unification remain open.

- The same rationale disclosure is shared by guided plans, standalone plans and single workouts, Coach chat and Quick Train/Studio. The final quota check uses actual post-periodization workout classification, not just scheduler counters. This is not full visual unification of all Coach entry flows.


## Goal-first planning (2026.12.goal-v1)

- Primary outcome and selected secondary outcomes drive the shared ranking context. The athlete retains control of activity selection, schedule, time ceiling and equipment. Specific muscle specialization and complementary work are explicit choices, stored with the plan.
- The pre-generation assessment compares the selected constraints with goal strategy and, when authorized, recorded or reported training frequency. A suggested activity mix never introduces a new activity or automatically changes the plan. The 65% emphasis, two-day suggestion and 30-minute suggestion are configurable product heuristics, not research-established optimal percentages or minimums.
- ACSM (2026), PMID 41843416, supports a goal-specific prescription: higher loading for strength, relevant weekly volume for hypertrophy and appropriate progression. The six/ten direct-set ranking references are soft, conservative heuristics, not required doses. Direct working sets are counted once for each matching target; different targets' counts must not be summed. No set equivalence for timed formats, no automatic future load increases and no filling unused time.
- Schumann et al. (2022), PMID 34757594: concurrent aerobic and resistance training is compatible with hypertrophy and maximal strength in the studied populations. Do not label running as inherently harmful to muscle gain; goal weighting and separation of demanding sessions are preferences, not universal incompatibility.
- Generation and review use the same native workout representation and a goal-quality gate for time limit, target coverage and unrelated strength exercises. Existing exercise, equipment, safety and calendar validation remain in force. Failure is a request to review the constraints, not permission to bypass them.
- Existing adaptive progression uses actual comparable linked sessions; no successful future exercise or muscle growth is presumed. Repetition changes are checked against the saved duration ceiling. Plan progress distinguishes adherence from recorded target attainment, and exposes recorded strength reports for basic Coach plans. User approval and plan version protection remain required.
- Remaining validation: physical-device and end-to-end generator tests across all activity types, lift-specific goal matching, stronger sport-specific strategies, individualized longitudinal measurement, and independent professional review. No claim that any plan is proven individually optimal.

## 3.3.2 — review and scheduling refinement (2026-12-17)

- A confirmed self-reported weekly routine may support scheduling a matching number of sessions even when recorded history is incomplete. This is a scheduling preference, not evidence of load tolerance, high-intensity experience, or readiness; available days, beginner/long-session limits and requested recovery remain separate. Explicit frequency and available-day constraints continue to apply. Numeric caps are product heuristics, not research-established cutoffs.
- Retain up to three goal-compatible strength recipe candidates per profile, using exercise suitability and movement coverage rather than random rotation. Prefer comparable alternatives within a bounded product scoring tier; preserve exercise identity and continuity across weeks. Composed strength recipes deduplicate by their actual main movements and method, not display titles. The 15-point score tolerance and preference penalties are product heuristics, not effect sizes.
- Reference review: ACSM 2026 (PMID 41843416), Currier 2023 (PMID 37414459), Kassiano 2022 (PMID 35438660). These support individualizing dose for goals and systematic, non-redundant variation, not a requirement to replace all movements every session. Professional review and full device/CI verification remain required.

## v3.3.2 — shared strength preparation and focus integrity

- The single workout and chat previews use the existing compact workout outline and adjacent preparation projection. Coach-authored conventional plan and chat recipes call the same single-workout preparation policy. A specific warm-up is added only if the executable duration allows it; no automatic increase of training load.
- Explicit single-workout muscle requests require working-set coverage and reject wholly unrelated primary muscle work. Warm-up sets do not count toward coverage. Rhomboids are recognized as back musculature.
- For long broad sessions, after distinct movement families have been covered, at most a second compatible movement from a family can be added to the shortlist. The existing working-set and duration bounds remain authoritative. Do not extend an isolated-muscle workout just to fill the requested duration.
- ACSM 2026 (PMID 41843416) supports progressive resistance training and higher weekly volume for hypertrophy; it does not establish a universal per-session dose. The 2021 time-efficient training review (PMCID PMC8449772) supports task-specific preparation with context-dependent effects; exact warm-up sets and timing remain product heuristics.
- Remaining release gates: validate all entry points, per-muscle recent and weekly dose, explicit goal/constraints, actual-versus-estimated time, and independent exercise-professional review. No superiority to professional coaches is established.

- Biceps selection now distinguishes reviewed curl families with different shoulder positions and grips, without claiming head isolation or a universally superior curl. Kassiano et al. (2025), https://pubmed.ncbi.nlm.nih.gov/39809454/, found regional differences in one trial; https://pubmed.ncbi.nlm.nih.gov/40082069/ compared matched resistance profiles. Evidence is limited and exercise selection still depends on individual tolerance, equipment, weekly work and progression. For a long isolated biceps/triceps session, three movements are a conservative default ceiling (chat honors explicitly required exercises); shorter sessions are not made longer with filler. This ceiling is an editorial heuristic, not an evidence-derived maximum.

## Shared order, observed dose and individual response (3.3.2)

- Nunes et al. (2021), https://pubmed.ncbi.nlm.nih.gov/32077380/ and ACSM 2026 (PMID 41843416): prioritize goal-specific movements early; no clear universal exercise-order advantage for hypertrophy. Conventional chat and plan composition use one explicit priority/compound/complementary movement ordering policy. Alternation of push/pull is an editorial programming option, not a safety guarantee.
- McCrary et al. (2015), https://pubmed.ncbi.nlm.nih.gov/25694615/: upper-body warm-up performance evidence is stronger than direct injury-prevention evidence. General warm-up now includes low-effort task-relevant alternatives and adjacent light practice can expand when time and effort warrant it. Do not claim bench-first increases injury risk or that rowing prevents injuries. Warm-up counts, intensity and preparation limits are editable product heuristics.
- Completed repetition-based working sets within seven days and two days are counted separately for primary and secondary muscle groups, excluding warm-ups, unfinished/future sessions and duplicate recordings. A small bounded preference score uses this evidence in both strength composers; it is not a hard volume limit, readiness diagnosis or measured hypertrophy. The latest unambiguous comparable target success provides a modest continuity preference; missing or unsuccessful data do not justify automatic increases.
- Further requirements: complete reviewed catalog metadata beyond current curated movement families, a shared entry-point audit, candidate comparison including explicit time/quality tradeoffs, and independent professional review. No clinical or professional certification is claimed.

## Entry-point audit: candidate selection and acceptance

- Chat generation now compares time-compatible validated strength candidates even without an available AI model, using the same bounded history-based recipe preference as the plan scheduler. A model can rank only candidates within the existing time compatibility gate; a preference is not proof of expected hypertrophy.
- Legacy Recovery Coach proposals can still be reviewed in the editor. Direct save and schedule now require library binding, native validation and executable time estimation. Unresolved proposals remain review-only.
- Competition catalog recommendations use deterministic tie-breaking instead of random shuffle; competition remains a shared result/metric specification, not a personalized prescription, and must not use private participant history.
- Home daily recommendation session factory remains a separate authored template/independent copy of historical training; it is not yet a full personalized composer. Additional Quick Train, editor, together, competition scoring and device-level flow verification are still required. Independent sports-science review and broad anatomy metadata review cannot be replaced by software regression tests.

## Personal time and live adjustment foundation

- Use only explicit actual set duration, actual rest and measured exercise transitions from finished independent conventional sessions in the last eight weeks. Median estimates require at least four samples across two sessions. Keep personal estimates separate from canonical execution time, never reduce planned rests, never count the same transition twice, and never apply to mixed or group-clock recipes. The estimate is bounded, not a claim of exact timing. Missing evidence leaves standard behavior unchanged. History remains consent-scoped by existing callers.
- Single-workout planning considers predicted time overruns and explains the personal estimate without changing the target clock; chat drafts expose a separate estimate when history permission is active.
- During conventional iPhone strength rest, two comparable completed sets below the next set's identical target at identical recorded load may display a quiet suggestion to review rest/load. No automatic change, unsolicited audio, numeric decrement, or claim about injury. Requires the existing audio Coach enablement; grouped modes excluded. Watch and Motion integration and explicit acceptance actions remain follow-up work.
- Independent training-science review, complete anatomical catalog audit, full entry-point convergence and physical device verification remain open. These are product rules, not a professionally validated coaching protocol.

## Anatomical metadata and candidate quality

- Reviewed strength families now expose qualitative joint actions and position/ grip emphasis where known. These fields inform local exercise ranking alongside existing goals, muscles, equipment and evidence. Unknown entries remain unreviewed; no invented stabilizer dose, muscle activation percentage, resistance curve or injury score.
- Anatomical alias handling explicitly distinguishes biceps femoris (hamstrings) from biceps brachii; explicit biceps/triceps chat selection reuses the shared muscle matcher.
- Repeated conventional multi-set movement blocks receive a modest preference penalty in candidate comparison, not a hard ban. Chat also accounts for predicted personal time overruns when selecting among validated recipes.
- Remaining catalog work: exercise-specific stabilizers, resistance curves, machine variants and technical complexity need verified source metadata and expert review. Research updates should be proposed and regression-tested before rules are changed; no automatic deployment from a publication or anecdote.

## Executable general strength preparation

General timed strength warm-up instructions are materialized after adjacent light practice is composed. Coach selects a reviewed, exact library movement (including the canonical RepDB rowing machine when gym access and equipment filters permit) using the upcoming movement patterns. Home/outdoor/shared or unknown equipment paths are conservative. If no appropriate entry is available, use the existing native free-strength timer with a low-effort preparation note. Its canonical portable form is narrowly recognized without a library ID; unknown exercises are still rejected. Duration, exercise-specific preparation, working sets and recording ownership remain unchanged. Warm-up movements do not count toward muscle-goal coverage or schedule variety. No new recorder or HealthKit session. The editor's improvement flow defaults to equipment-free preparation. Automatic selection is a conservative heuristic, not a claim of optimal individual injury prevention. Existing non-Coach library recipes are not migrated. Physical device verification and all exact-commit CI gates remain required.

### Rowing machine resistance
The same canonical rowing-machine identity may occur in general warm-up and main work. Structured optional `target_resistance_level` (1–10) survives Codable, expansion, legacy planned-exercise conversion and native strength log creation; it is independent of effort RPE and kilograms. General rowing warm-up defaults to level 2; existing explicit main levels are preserved, otherwise level 4 is an editable suggestion when an eligible timed main rowing block is already present. No automatic insertion of demanding rowing into a strength recipe. The damper/setting alone does not determine physiological intensity; adjust to machine and athlete. Native/device CI remains required.

### Follow-up: preparation and machine feedback (staged)
Reviewed joint action overlap and shared primary muscle groups can reduce an extra preparation set for a subsequent related lift, but not remove all local practice or reduce high-effort (RPE 9+) preparation. For an explicitly easy timed cardio segment of at least six minutes, the existing free-strength general preparation may be shortened by up to two minutes, retaining at least two minutes and all specific sets. These are conservative product heuristics, not injury predictions. Same-session machine feedback requires two comparable recorded high-effort attempts and explicit resistance/time/RPE targets; no automatic changes or cross-machine comparisons. A private observation helper retains actual setting, time, distance and reported effort together, and is surfaced only in the existing consent-gated private Studio review. It is not used to automatically choose resistance or transmitted to the cloud. Native compile, full tests, integration and physical-device validation remain required.

### Watch live review (staged)
Phone and Watch share the same pure repetition-shortfall and machine-effort predicates. The authoritative iPhone snapshot may carry a set-scoped review; offline Watch checks only the immediately preceding two user-confirmed durable commands, matching exercise identity, load basis and original prescription. Missing, skipped, duplicate, warm-up, grouped or shared-order evidence suppresses advice. Review is visible only on the existing rest screen while Audio Coach is enabled; no new voice cue, haptic, timer, automatic target change or cloud request. Confirmed Motion repetitions already use the same completion path. Explicit changes use existing controls. Apple Watch compile and physical testing remain required.

### Watch spoken rest offer and Motion acceptance (staged)
One concrete action only: extend the current rest by 30 seconds using the existing durable add-rest command. A local Watch-owned routine voice may make the offer once per review during an active rest, when enough time remains. Voice-off, busy speech, unavailable ownership, inactive view, stale deadline, grouped/shared execution and uncertain results suppress the prompt or response. When opted in, the existing account/route-calibrated AirPods sampler opens only after the utterance completes; a nod accepts, shake or ambiguity does nothing. The existing watchOS primary hand shortcut targets +30 seconds during a bounded response window, not starting the next set. Manual controls remain available. No automatic change to weights, resistance, reps or other plan data. This does not send interactive questions to an iPhone-owned voice lease; the visual review remains available. No new sensor engine. Native compilation, UI sizing, physical AirPods/double-tap behavior and recovery/ownership testing remain unverified.

### Live suggestions preference (staged)
An optional explicit opt-in in the existing strength Audio Coach template and runtime configuration (legacy missing means off). The standard strength/hybrid editor stages it with Save/Discard; active iPhone and Watch strength settings edit only the current workout through their existing configuration paths. Visual review depends on the new switch rather than voice; spoken prompts additionally require Audio Coach and speech ownership. Disabling suggestions or voice cancels an outstanding Watch question, and acceptance rechecks both settings. Ordinary set, rest, countdown and safety cues are unchanged. No new independent settings store. Cross-device propagation and persisted restoration require native testing; no claim of live bidirectional synchronization beyond existing configuration paths.
