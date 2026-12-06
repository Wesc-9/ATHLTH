# 3.1.6 resource and dead-code cleanup

- Reviewed the 3.1.6 source snapshot. 12 exact image duplicate groups account for 3,266,428 redundant source bytes before asset compilation. Watch and phone assets and icon appearances are separate logical resources; don't remove them just because their bytes match.
- The three machine calf raise WebP files are byte-identical to standing calf raise files (82,118 bytes). Preserve both exercise IDs, instructions, favorites and history; resolve the same three frames via a complete-pair fallback, preferring any later dedicated images. Keep the offline archive validator aligned and test missing frames.
- Removed unreachable private methods and view fragments from the application root, exercise editor, workout catalog and exercise library. No public APIs, migrations, compatibility records, persisted keys, privacy controls or tests were removed.
- Asset catalog hero roles remain distinct pending measurements from the compiled archive and an exhaustive reference audit. Source duplication does not establish duplicate installed Assets.car bytes.
- No TestFlight upload authorized by this cleanup. Existing exact-commit acceptance checks remain in force.
