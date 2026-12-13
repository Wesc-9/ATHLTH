# Private health-profile synchronization (3.2.2)
- Explicit opt-in on each device, off by default. Separate from Apple Health access, training backup, AI and social sharing.
- Sync only the saved HealthProfileBasics: birth date, calculation sex, weight, height, maximum heart rate and its selected source metadata (including source workout ID/date if selected). No raw HealthKit samples, routes, sleep, HRV or notes.
- Heart-rate zones are derived from saved maximum heart rate; watch uses existing paired-phone workout transfer. No new direct watch backend access.
- Owner-only RLS and optimistic revision/consent generation. Revoke clears live payload; retains a minimal disabled row until account deletion. Other devices stop when they next connect. Local profile stays usable.
- Conflicts require choosing local or account copy; no clock-based overwrites. Server values are not end-to-end encrypted; base64 is serialization, not encryption. No use of iCloud or new public/admin UI.
- Verify hosting/DPA, provider retention, disclosures and deletion/export procedures before public release. See TRAINING_DATA_PRIVACY_RELEASE.md. Do not claim immediate deletion from provider recovery backups.
- Required device tests: consent declined/offline, enable on iPhone and iPad, HRmax and zone parity, conflicting local data, remove value, revoke with stale device, sign-out/account switch, account deletion, paired Watch workout transfer. No automatic TestFlight authorization.
