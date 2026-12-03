# ATHLTH 3.1.2 strength history sync

The app intentionally stops strength-history synchronization if it cannot read the durable deletion ledger. This prevents a stale device from restoring an already deleted workout.

- Repository migration: `20261202120000_account_strength_workout_deletions.sql`.
- ATHLTH Developer database: the identical migration was applied on 2026-12-03 and is recorded in the remote ledger as `20261203082438`, `account_strength_workout_deletions`. The application preserves existing workout rows during installation. Do not replay this migration against that project as a second schema change merely because the ledger timestamps differ; verify the schema and reconcile migration history separately.
- Verified after deployment: deletion table and marker column, owner policies and row-level security, enabled deletion trigger, and no anonymous read access. Disposable migration/authorization regression passed before deployment. This is not proof of actual two-device synchronization.

## Device acceptance (test account)

Save a test strength workout on iPhone and verify it appears exactly once on a second device. Take the second device offline, delete the test workout on iPhone and allow that deletion to sync, then reconnect the second device. Confirm that both devices show the deletion and that a stale local copy cannot recreate it. Verify that a second account cannot see the test account's history. Do not use real workout history for deletion testing.
