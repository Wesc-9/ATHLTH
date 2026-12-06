# ATHLTH Coach – route intelligence (3.1.5)

## Implemented baseline
- Explore's dedicated Discover a route action opens the existing Coach editor with walk/run, distance, surface, elevation and start radius; defaults to a loop from current location. Existing manual and text-led creation remain separate.
- Apple Maps pedestrian geometry is authoritative for generated routes, never model-produced coordinates. Local park/trail/pedestrian search provides real candidate waypoint seeds. The existing ±5% distance policy applies. Candidate coordinates are sent to Kartverket for optional elevation estimates only after the user chooses generation with the disclosed terrain setting enabled.
- Cached Kartverket surface classifications are used only for a close matching route. Unknown remains unknown. An Apple on-device model can rank a shortlist of similarly scored real candidates; deterministic selection works without it. No precise location or profile is included in that model prompt.
- Traffic, access restrictions, current conditions, arbitrary segment surface and national/international coverage remain incomplete. A local POI search is not verification of those attributes.

## Evidence rules
| Reference | Application | Limits |
|---|---|---|
| Minetti et al. (2002), [Energy cost of walking and running at extreme uphill and downhill slopes](https://doi.org/10.1152/japplphysiol.01177.2001) | Uphill gradient changes energy cost; use known elevation for matching preferred workload. | Not a validated athlete-specific time prediction or universal flat/hilly cutoff. |
| [Surface compliance and running biomechanics, systematic review/meta-analysis](https://doi.org/10.1080/14763141.2023.2236058) | Respect surface choice; surface can influence loading. | Do not infer individual injury risk or guarantee injury prevention from softer ground. |
| [Community-based green exercise, systematic review/meta-analysis](https://doi.org/10.1080/17437199.2025.2597312) | Support nature as a preference when actual land-use data supports it. | Does not prove a particular route is beneficial, scenic or safe. |

Scoring thresholds are product heuristics, not published clinical cutoffs. Version and review source records as the existing Coach evidence library evolves. Retrieve concise relevant rules rather than sending complete papers or training the Apple model.

## Next routing-provider layer (not deployed)
- Use a licensed/managed or self-hosted pedestrian routing graph (e.g. [Valhalla](https://valhalla.github.io/valhalla/api/route/api-reference/) or [openrouteservice](https://giscience.github.io/openrouteservice/api-reference/endpoints/directions/extra-info/)). Return segment geometry, lengths, surface, legal foot access, crossing/road class, gradients, source timestamps, confidence and unknown portions. Support loop and one-way generation with bounded searches. Keep credentials server-side and comply with licensing/attribution.
- Norway: [Kartverket Turrutebasen](https://www.kartverket.no/geodataarbeid/det-offentlige-kartgrunnlaget-dok/turruter/), terrain elevation, and [NVDB](https://api.vegdata.no/) for road attributes where available. Worldwide: OSM path/land-use/access data, with explicit coverage gaps.
- Tool-calling on Apple [Foundation Models](https://developer.apple.com/documentation/foundationmodels) can request local candidate areas, route generation and evidence retrieval; validate every tool argument, route ID and result. Never treat a model-generated coordinate as a route.
- Hard constraints (pedestrian access when verified, max start radius, distance, continuity) precede soft preference scoring. Treat unknown access and safety as unknown, not safe. Explicitly distinguish surface coverage, data-derived estimates, current conditions and user preferences. Do not silently relax constraints.
- Test rural/urban/coastal/forest routes, no GPS/manual map origin, failed provider, missing surfaces, round-trip overlap, accessibility, rate limits, location permissions, unavailable Apple Intelligence and stale requests.
