# ATHLTH Coach — evidence governance

Runtime registry: `ATHLTHUniversalCoachPolicy.evidenceSources` in `ATHLTH/Planning/AIProgramService.swift`. Version 2026.12.v9, reviewed 2026-12-05. The app uses reviewed principles, not raw literature or remote instructions.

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
