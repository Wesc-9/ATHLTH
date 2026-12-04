# ATHLTH Coach — evidence governance

Runtime registry: `ATHLTHUniversalCoachPolicy.evidenceSources` in `ATHLTH/Planning/AIProgramService.swift`. Version 2026.12.v8, reviewed 2026-12-05. The app uses reviewed principles, not raw literature or remote instructions.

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
