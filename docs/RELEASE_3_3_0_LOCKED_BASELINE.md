# ATHLTH 3.3.0 — locked baseline

- Release branch: `release/v3.3.0` (leave unchanged)
- Frozen source branch: `locked/v3.3.0`
- Backup: `backup/v3.3.0-locked-before-v3.3.1`
- Verified TestFlight source: `5c4a9ceee3a53ca8721cc333ed833b2257689127`
- Marketing version / build: 3.3.0 (166)
- TestFlight workflow: https://github.com/Wesc-9/ATHLTH/actions/runs/49582708278 (success, 2026-12-15)
- Next active branch: `release/v3.3.1`, version 3.3.1 build 167.

Freeze is repository policy and independent references, not enforced branch protection. Build 166 used a user-authorized beta-only CI exception: successful unchanged-source unit, backend, hybrid and Watch evidence was reused; extended UI, iPhone and remaining iPad/performance gates were deferred. Physical archive, signing and upload validation passed. The 3.3.1 branch restores ordinary exact-commit release gates and removes the build 166 exceptions. Do not upload 3.3.1 to TestFlight without fresh explicit authorization.
