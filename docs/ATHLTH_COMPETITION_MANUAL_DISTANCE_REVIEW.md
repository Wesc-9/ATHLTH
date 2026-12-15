# Competition manual distance review (3.3.0)

Client work is staged, not released. The pending SQL must be converted to a new migration with the Supabase CLI, validated against the full migration chain and reviewed on a disposable database before deployment. Do not deploy the client or enable the capability before all approval, evidence privacy, timeout and older-client tests pass. No write to HealthKit or workout history is allowed.

Only shared workout events (exercise scoring version 2) and distance-in-fixed-time targets are supported by this first contract. Manual correction of a fixed-distance race's target is not valid. Intervals, AMRAP and grouped circuits need dedicated locked result contracts; do not substitute whole-session distance.

Photo is optional, resized to 768 px, JPEG max 120 KB, no original file metadata, fetched only on demand. Server must check accepted participants, all result submissions before disclosure, immutable reviewer roster and score, duplicate/rejected result handling, no self approval, no automatic approval. A rejected or expired manual report has no score until a new valid report receives every required approval. Photo must not be public or retained beyond review. Server availability is fail-closed: the new manual-distance submit action never falls back to legacy submission.
