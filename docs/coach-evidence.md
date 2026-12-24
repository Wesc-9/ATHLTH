# ATHLTH Coach — evidence governance

Runtime registry: `ATHLTHUniversalCoachPolicy.evidenceSources` in `ATHLTH/Planning/AIProgramService.swift`. Version 2026.12.v12, reviewed 2026-12-21. The app uses reviewed principles, not raw literature or remote instructions.

## Reviewed starting set
- ACSM position stand (2026), overview of 137 systematic reviews: https://doi.org/10.1249/MSS.0000000000003897 — strength/hypertrophy/power; healthy adults. Progressive goal-specific training, no mandatory failure.
- Cowley et al. (2026), systematic review/network meta-analysis: https://doi.org/10.1007/s40279-026-02428-1 — advanced formats not consistently superior for hypertrophy; heterogeneous interventions and sparse direct evidence for some methods.
- BJSM prospective cohort of 5,205 runners (2025): https://doi.org/10.1136/bjsports-2024-109380 — single-session distance spikes associated with injury; not causal or an individual safe threshold.
- WHO physical activity guidance (2020): https://www.who.int/europe/news-room/fact-sheets/item/physical-activity — walking/aerobic activity and population-level weekly recommendations; not a single-session target.

## Maintenance
1. Search PubMed and official ACSM, WHO, BJSM and Sports Medicine publications weekly for new guidelines, systematic reviews and relevant high-quality primary studies, corrections and retractions. Deduplicate DOI/PMID against the current registry.
2. Record citation, publication date, study design, population, comparator, outcomes, limitations and relevance to an actual planner decision. Distinguish abstract-only assessment from full text review. Do not treat recency as quality.
3. Propose specific rule changes, conflicting evidence, tests and version bump. Never promote automatically discovered text to an executable prompt. Require explicit maintainer review before modifying approved rules or deploying.
4. Verify library identities, equipment exclusions, injury restrictions, time budget, intensity, selected muscle coverage, and deterministic fallback. Run targeted XCTest and iPhone/iPad smoke tests. Record review date and rationale; retain previous version in Git history.
5. No user workout, health or account data is included in research searches. No claims of clinical review unless performed by a qualified reviewer.

A scheduled ChatGPT research watch may surface proposals; this is not a remote app updater. New reviewed rules ship through the normal release process.

## v9 personal plan intake and workload boundaries

- Verified Apple Foundation Models uses the local SystemLanguageModel when available; it ranks enumerated approved candidates and has no browsing tools or authority to set dates, loads, or IDs. Invalid or unavailable rankings use the deterministic candidate order. See https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel.
- ACSM 2026 (https://pubmed.ncbi.nlm.nih.gov/41843416/) and the 2023 resistance-training network meta-analysis (https://pubmed.ncbi.nlm.nih.gov/37414459/) support goal-specific prescription and individualized adherence, not mandatory daily training. WHO guidance (https://www.who.int/europe/news-room/fact-sheets/item/physical-activity) is a population-level target, not a required starting workload. Concurrent aerobic/strength evidence (https://pubmed.ncbi.nlm.nih.gov/34757594/) supports combining modalities while considering goal and recovery.
- The 2–5 automatic weekly frequency defaults, 28-day exposure count, long-session and beginner caps, self-reported frequency ceiling and extra-recovery rules are conservative product heuristics, not validated individual risk thresholds. Explicit user frequency is still respected. Extra recovery filters candidates with explicit demanding markers and reduces composed strength effort/volume; it is not medical clearance. Missing history never permits an automatic increase solely on self-reported capacity.
- Plan intake keeps user-selected activity distribution; primary outcome changes strength intent and is placed first in the model ranking context. New settings are scoped to the current plan draft. Simple/Advanced are presentation modes, not different execution recipes.
- Remaining validation: independent qualified exercise-professional review, actual load/readiness model (sleep/HRV and uncertainty), mixed-mode workload, date-bound goals, per-muscle weekly volume and individualized progression, end-to-end device tests. No live literature retrieval or automatic rule deployment.

## Weekly exposure and adaptation review
- Weekly recorded exposure includes available completed HealthKit workouts (linked and unplanned), deduplicated by workout UUID, restricted to actual calendar dates. It is not a physiological load score or proof of recovery. Separate planned targets, recorded activity, missing evidence and consented readiness signals.
- Easy-run duration progression uses two explicitly linked same-recipe recordings and athlete confirmation; the small 5%/120-second cap is a conservative product heuristic, not a validated individual threshold. Do not infer pace progression from speed alone. Preserve warm-up and cooldown during shortening. Route-specific and pace/distance-constrained sessions are excluded.
- Explicit two-week review can look ahead 14 days; proposals still require individual approval and are version checked. Moves remain within a week, on available weekdays for Coach-created plans, and within the explicit end date. No catch-up session is added automatically.
- Remaining: independently reviewed physiological load model, comparable measured intensity and effort, validated distance/pace progression, external professional review and successful end-to-end device builds. Do not claim these are complete.

### Session-RPE (self-reported internal load)
- Haddad et al. 2017, PMID 29163016 (https://pubmed.ncbi.nlm.nih.gov/29163016/) reviews validity and limitations across sports; Halson 2014 (https://doi.org/10.1007/s40279-014-0253-z) discusses session-RPE as session duration in minutes multiplied by perceived effort. These support monitoring, not an individualized injury-risk threshold.
- Use only a separate voluntary whole-session 0–10 rating attached to a completed recording and its recorded duration. Keep planned RPE and actual set RIR separate. Account-scoped, device-local data. No upload, automatic treatment or plan changes. Show rated count alongside the partial sum; no zero imputation. The 24-hour input window is a product limit, not a validated recall interval; delayed retrospective ratings may be less reliable than standardized post-session collection. Future work: timely collection in all completion flows and independent validation of workload-driven adaptation.


## v10 exercise selection and muscle emphasis (2026-12-07)

Reviewed against ACSM 2026, the Kassiano exercise-variation review (PMID 35438660), and the Nunes exercise-order meta-analysis (PMID 32077380). The latter supports putting the lift for which strength is a priority earlier in a workout; it does not establish a universal hypertrophy order.

Exercise-specific preference register (direct comparisons or systematic reviews; no universal ranking):
- Seated leg curl vs prone: Maeo et al. (2021), DOI 10.1249/MSS.0000000000002523. Greater growth of biarticular hamstrings in the seated group; specific training protocol and small study.
- Overhead vs neutral cable elbow extension: Maeo et al. (2023), PMID 35819335. Greater triceps growth in the overhead condition; not a blanket recommendation for people with shoulder limitations. Only the reviewed cable exercise identifier receives the direct-study bonus.
- Knee extension vs leg press: 2026, PMID 41630124. Greater rectus femoris growth in knee extension, comparable overall quadriceps gains in this comparison. Complementary knee-extension and multi-joint work, not replacement of leg presses.
- Gluteus maximus hypertrophy: 2025 systematic review, DOI 10.3389/fphys.2025.1542334; Plotkin et al. 2023, DOI 10.3389/fphys.2023.1279170. Multiple viable hip extension exercises, with different ancillary muscle emphasis.
- Standing vs seated calf raise: 2023, PMID 38156065. Greater gastrocnemius growth with standing raises, similar soleus changes; neither variant is prohibited.

Runtime: the shared policy uses stable catalog slugs, existing primary/secondary muscle and equipment metadata, difficulty, and existing exercise-use labels. Reviewed movement families distinguish, for example, knee flexion vs hip hinge, horizontal vs vertical pull, and lateral vs rear deltoid work. Unknown and private exercises remain eligible through the existing metadata/fallback; no invented source citation or efficacy rating. The six-point hypertrophy preference and other scores are editorial heuristics, not effect sizes or proof of superiority. The model may rank eligible choices within deterministic tiers; no browsing or medical judgment.

Plan/single-workout generator, chat/Quick Train workout factory and dedicated strength suggestion planner reuse these selection helpers. The full plan considers comparable weekly primary-muscle sets as a bounded overlap penalty, not an individualized volume target or recovery prediction. Traditional strength preparation is added only when the actual executable estimate leaves room; no reduction in prescribed set rest to force a warmup. Source-specific rationale is shown when applicable to a hypertrophy proposal. Study registry and catalog mappings require normal release review; never deploy discoveries automatically.

Remaining: review all licensed/native exercise records for muscle and movement metadata individually, improve regional and secondary-muscle dose validation, independently review with a qualified exercise professional, and verify the new rules with iPhone/iPad and executable timeline tests. Current review is based on accessible published articles/abstracts and catalog names, not an exhaustive independent systematic review. All numeric ranking weights are provisional product heuristics.


## v10 follow-up: account preferences and conservative progression

- Account-scoped exercise favorites supply a soft positive ranking signal for eligible candidates, never overriding equipment, injury, activity or library identity filters. Shared chat workouts ignore personal favorite and history signals. No extra remote reads or separate favorite database.
- New single-session repetition suggestions require two independent, recent, exactly comparable sessions, matched working-set count, prescribed reps, recorded and prescribed weight, and successful target evidence. An additional rep is only proposed if both recordings already achieved it with recorded RIR >= 2; no kilogram increase. Missing or ambiguous latest evidence vetoes the suggestion. This is a conservative product rule, not an experimentally validated personalized progression model.
- Primary and secondary planned working sets are counted separately. Weekly overlap ranking uses lower weight for indirect overlap; values are descriptive tags, not measured fatigue or equivalent hypertrophy sets.
- Single-session intake can explicitly opt into the existing readiness freshness gate and extra recovery preference. No health information is required; absent or stale measurements cannot establish readiness.
- Shared candidate validation checks native targets, groups, exact library identity and actual estimated duration. This is an executable-recipe gate, not a clinical validation gate.
- Strength suggestion replacements are ranked by reviewed movement family, primary-muscle overlap and favorites, with user selection still required. This does not automatically substitute a live workout or transfer weight between exercises.
- Cardio chat distinguishes easy/steady/interval requests and reuses the existing exposure-bounded running and walking recipes. No inferred threshold pace, hill gradient, VO2max or individual injury risk.

Remaining: individual catalog metadata review, richer regional muscle taxonomy, robust progression for other load types and over multiple weeks, live-session replacement, explicit negative exercise preferences, and independent exercise-professional/device validation. Test completion must be checked before distribution.


## Coach endurance follow-up

The generator differentiates easy, steady, longer easy and controlled threshold-oriented sessions. Threshold-oriented work is an RPE-based controlled session, not an estimate of lactate threshold, threshold pace or VO2max. It requires at least eight recent recorded runs and adequate familiar duration, with fallback to steady or easy when evidence is insufficient. Automatic multi-week composition uses a familiar easy session before a quality opportunity, with at most one such opportunity per generated week in the Coach-composed cardio path. Foundation/recovery weeks are easy. A selected target date permits shorter easy sessions during the preceding week; this is not a race-specific taper model. The duration fractions and session-count limits are conservative editorial heuristics, not study-derived individualized prescriptions. Future planned workouts are not treated as completed evidence. Original route and saved library prescriptions are preserved. Device and full Swift regression validation remain necessary.

Follow-up: a bounded preference for repeated reviewed multi-joint exercise IDs on corresponding weekdays supports continuity without forcing the same workouts. The scheduler avoids new composed quality cardio immediately adjacent to another generated quality session or known demanding session. Generated weekly running/walking minutes are compared against the recorded four-week average and trigger an advisory when exceeded; this is not a medically validated safety limit, and does not include existing locked sessions without duration evidence. Walking titles reflect actual selected work, not just the requested purpose.


## v11: distance goals, outdoor hills, and evidence-aware plan review

Wang et al. (2023), PMID 37163550, systematic review/meta-analysis of endurance taper: supports reduction of precompetition training volume in trained athletes, with individualized frequency/intensity. Review windows of 7/10/14 days by distance are conservative product defaults; they are not claimed optimal or a complete race taper. The review of uphill running (2026), PMID 42536523, supports a potential sport-specific stimulus; many studied protocols use maximal sprints and do not validate the submaximal ATHLTH hill recipe. Hill sessions require explicitly confirmed outdoor setting and recent exposure, suggest familiar gentle terrain, and prescribe no fabricated gradient, route, pace or treadmill setting. Distance recognition rejects ambiguous or unsupported goals. A plan review can use permitted recent running evidence to offer one reversible duration change for a compatible near-term easy session. Existing completed/shared/locked sessions remain protected; proposals require approval. No automatic plan edits or catch-up workouts.

### Muscle-load allocation and missing evidence
- The existing 14-day display and 42-day baseline retain recorded-session duration and actual completed primary-muscle sets. Allocate exercise minutes by completed-set count, retaining unmapped sets in the denominator; secondary muscle groups receive half the allocation weight of a primary group and never add completed-set counts. Normalize overlapping anatomy labels to one group. This is a conservative app heuristic, not a validated measure of activation, tissue recovery, or injury risk. A neutral soreness entry alone does not imply measured readiness. No changes to clinical thresholds or the reviewed evidence registry.


## Coach chat — research-grounded education and proposals

General on-device chat receives the same approved evidence registry principles and limitations as the existing planners. Narrow reviewed distance and resistance-training education replies have deterministic fallback wording and allowlisted source IDs. Other free-text model replies are not independently verified or automatically cited. No live literature fetch, new health upload, or automatic prescription. The existing workout factory and quality gate remain authoritative; limited aerobic evidence may yield fewer distinct alternatives rather than an invented harder workout. The chat and workout preview expose relevant registry references as general principles, not validation of the particular recipe. Registry updates still require maintainer approval and regression tests. Independent professional review and real-device validation remain pending.


### Daily training recommendations and calendar protection

The shared daily training level separates established activity-specific exposure from recent fatigue, uses only permitted current observations, and protects the next calendar day of scheduled training or an explicit dated event goal. The four levels are product heuristics, not research-derived thresholds. Missing data cannot authorize progression. A distance revision preserves existing settings and is revalidated by the existing recipe gate. Strength progression continues to require comparable completed sets, not a wearable score alone. No calendar changes are applied without confirmation.


## v12 — 2026-12-21 research review (release/v3.3.5)

Maintainer requested implementation. Publisher preview and PubMed abstracts checked; neither final full text was accessible. These are conservative candidate-ranking changes, not numerical research prescriptions or independent clinical validation. The prior runtime registry was v11; the header had lagged at v10.

- Remmert et al., Sports Medicine, published 2026-12-08, systematic review and multilevel meta-regression: DOI https://doi.org/10.1007/s40279-026-02590-6, PMID 43155272. Direct lift-specific set counts better characterized strength; fractional muscle-specific counts better characterized hypertrophy in the models. Positive but diminishing returns; the estimated statistical detectability points (~2 direct and ~11 fractional sets) are NOT optimal dose limits. The publisher preview does not establish a universal individual target; data at very high volumes are sparse, and fractional indirect weighting is an analytical assumption. The final participant count and full methodology were not independently checked.
- Tundidor-Duque et al., Medicine & Science in Sports & Exercise, published 2026-12-08, randomized parallel trial: DOI https://doi.org/10.1249/MSS.0000000000004228, PMID 43159536. 32 physically active men, eight weeks, squat-based resistance program; short versus long running intervals with matched total interval volume, compared with resistance alone. Similar hypertrophy across groups; aerobic improvement with concurrent training; smaller heavy-load strength gains in both concurrent groups; short intervals better maintained squat performance during training. No generalization to every athlete, intensity, running dose or explosive exercise.
- IARC timing-of-activity observational study (DOI 10.1038/s43856-026-02018-2) surfaced in scheduled review. No rest/recovery rule changed: observational long-term health outcomes cannot establish an individualized post-workout recovery prescription. No automatic time-of-day restriction or exercise-library re-ranking.

### Implementation and validation
- Score already eligible recipes using bounded, soft concentration penalties: conventional main-phase comparable sets only. Strength counts by exercise identity; hypertrophy compares direct muscle sets and indirect counts separately (half-weight for ranking only). The 3/8-set onset and 24-point bounded penalty are editorial scoring defaults, NOT study estimates, caps, or physiological measures. No change to prescribed set count, RPE, load, or restrictions. Existing weekly overlap ranking remains and combines with the per-session score; high-concentration recipes may still win when appropriate.
- In generated hybrid plans (strength/circuit plus running), keep the existing chosen-mode quotas and dates. Primary strength/power goals prefer easy cardio adjacent to strength and controlled short intervals rather than long threshold work when eligible; balanced goals can prefer shorter intervals; muscle-growth and explicit endurance priorities keep the existing endurance purpose. Apply only to generated running recipes, retaining existing exposure, recovery, phase and quality gates. An adjacent future generated strength day is inferred only from the next quota selection and actual chosen date; fixed scheduled strength dates are also considered. No existing or user-authored workout is changed. This is a scheduling heuristic, not replication of the trial.
- Add seven focused XCTest methods in `Tests/ATHLTHCoachEvidenceV12Tests.swift`: direct/indirect scoring, bounded non-cap strength scoring, weekly overlap, goal precedence, hybrid protection, recovery/exposure preservation, and registry references. Run these plus existing Coach planner tests on macOS/Xcode; device smoke testing remains required. No TestFlight upload or deployment requested.

## Single-session sets and complementing a workout (2026-12-24)

- Sources: ACSM position stand 2026 (2–3 sets per exercise for strength, about 10 weekly sets per muscle group for hypertrophy; https://acsm.org/resistance-training-guidelines-update-2026/) and Krieger 2010, meta-analysis of single versus multiple sets for hypertrophy (PMID 20300012: multiple sets had a larger effect than one; 2–3 versus one was a trend). Reviewed from the ACSM summary and the abstract, not full text.
- Owner decision: the Coach session composer (chat, Quick Train and "Improve workout") uses three working sets as standard. Two sets remain for an easy day, for a muscle that is not recovered, or when the chosen time cannot hold three. Two sets are not wrong; three is a product default inside the recommended range.
- Limited time: shorten rest to 90 seconds in sessions under 45 minutes (never for maximal strength), then remove lower-priority exercises, then reduce to two sets for all. Requested exercises and muscle groups are never removed. At most 18 working sets.
- "Improve workout" prefers movement patterns the workout lacks, and holds back exercises of a family already present and muscles with six or more sets in the session. These weights are product heuristics, not measured thresholds.
- The multi-week plan generator still uses its own starting volume and is unchanged.
