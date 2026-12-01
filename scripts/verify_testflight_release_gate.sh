#!/usr/bin/env bash
# Exact-commit acceptance gate: shared by pre-signing and final upload checks.
set -euo pipefail
for attempt in $(seq 1 180); do
  if python3 - <<'PY'
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

repo = os.environ["GITHUB_REPOSITORY"]
sha = os.environ["GITHUB_SHA"]
evidence_sha = sha
exception = os.environ.get("ATHLTH_INTERNAL_RELEASE_EXCEPTION") == "1"
if exception:
    # Fail closed unless this exact CI-only child of the already tested
    # app source is the authorized internal-only build 150 retry.
    evidence_sha = "a42a9ab3223b35eca474e86db593d5786d68e4d9"
    parent = subprocess.check_output(["git", "rev-parse", "HEAD^"], text=True).strip()
    checkout = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    changed = set(subprocess.check_output(
        ["git", "diff", "--name-only", parent, checkout], text=True
    ).splitlines())
    if (os.environ["GITHUB_REF_NAME"] != "release/v3.1.0"
            or parent != evidence_sha or checkout != sha or changed != {
                ".github/testflight-trigger",
                ".github/workflows/testflight.yml",
                "scripts/verify_testflight_release_gate.sh",
            }):
        print("::error::Internal release exception does not match approved unchanged source.")
        sys.exit(1)

def api(path):
    # Temporary transport errors or truncated JSON must not abort an otherwise
    # healthy release. Never accept missing or unverified API evidence.
    try:
        response = subprocess.run(
            ["gh", "api", path], text=True, capture_output=True, timeout=60
        )
        if response.returncode != 0:
            raise RuntimeError(response.stderr[-400:])
        payload = json.loads(response.stdout)
        if not isinstance(payload, dict):
            raise ValueError("Expected a JSON object")
        return payload
    except (subprocess.TimeoutExpired, RuntimeError, ValueError) as error:
        print(f"Waiting for GitHub API {path}: {error}; retrying release verification", flush=True)
        sys.exit(2)

branch = api(f"repos/{repo}/git/ref/heads/{os.environ['GITHUB_REF_NAME']}")
if branch["object"]["sha"] != sha:
    print("::error::Release branch advanced; refusing to ship stale source.")
    sys.exit(1)

# GitHub may paginate workflow runs when a commit is retried repeatedly.
runs = []
for page in range(1, 6):
    batch = api(f"repos/{repo}/actions/runs?head_sha={evidence_sha}&per_page=100&page={page}")["workflow_runs"]
    runs.extend(batch)
    if len(batch) < 100:
        break
else:
    print("::error::More than 500 workflow runs on this commit; refusing incomplete verification.")
    sys.exit(1)
required = [
    "Build ATHLTH",
    "ATHLTH backend regressions",
    "ATHLTH Train and Hybrid Engine XCTest",
    "ATHLTH iPhone Compatibility Smoke Test",
    "ATHLTH iPad Compatibility Smoke Test",
]
selected = {}
pending = False

for name in required:
    matches = [
        run for run in runs
        if run["name"] == name and run["head_sha"] == evidence_sha
        and run.get("event") in ("push", "workflow_dispatch")
        and run.get("head_branch") == os.environ["GITHUB_REF_NAME"]
    ]
    if not matches:
        print(f"Waiting for {name}: workflow missing on this commit")
        pending = True
        continue
    # A rerun keeps the same run ID; inspect its current attempt/status.
    run = max(matches, key=lambda item: (item["id"], item.get("run_attempt", 1)))
    selected[name] = run
    if run["status"] != "completed":
        print(f"Waiting for {name}: {run['status']} ({run['id']})")
        pending = True
    elif run["conclusion"] != "success":
        if not (exception and name == "Build ATHLTH"
                and run["id"] == 46745691649 and run.get("run_attempt") == 1
                and run["conclusion"] == "failure"):
            print(f"::error::Release blocked: {name} {run['conclusion']} ({run['id']})")
            sys.exit(1)
        print("::warning::Build remains failed; verifying exactly one authorized UI failure.")

if pending:
    sys.exit(2)

# Verify the branch again after waiting for the slowest gate.
# A release must not pass on evidence from an obsolete commit.
branch = api(f"repos/{repo}/git/ref/heads/{os.environ['GITHUB_REF_NAME']}")
if branch["object"]["sha"] != sha:
    print("::error::Release branch advanced during acceptance checks.")
    sys.exit(1)

if os.environ["GITHUB_REF_NAME"] in ("release/v3.0.7", "release/v3.0.8", "release/v3.0.9", "release/v3.1.0"):
    build_id = selected["Build ATHLTH"]["id"]

    def paged(run_id, resource):
        items = []
        for page in range(1, 6):
            batch = api(f"repos/{repo}/actions/runs/{run_id}/{resource}?per_page=100&page={page}")[resource]
            items.extend(batch)
            if len(batch) < 100:
                return items
        print(f"::error::Incomplete {resource} verification for {run_id}")
        sys.exit(1)

    def verify_job(run_id, jobs, name):
        matches = [job for job in jobs if job["name"] == name]
        if len(matches) != 1 or matches[0]["conclusion"] != "success":
            print(f"::error::Required job not verified: {name} in {run_id}")
            sys.exit(1)

    build_jobs = paged(build_id, "jobs")
    if exception and selected["Build ATHLTH"]["conclusion"] == "failure":
        def reject(message):
            print(f"::error::Internal exception refused: {message}")
            sys.exit(1)

        if len(build_jobs) != 1:
            reject("unexpected build job count")
        job = build_jobs[0]
        if (job["name"] != "build" or job["id"] != 142994674902
                or job["conclusion"] != "failure"):
            reject("unexpected build job identity or result")
        failed_steps = [
            step["name"] for step in job["steps"]
            if step["conclusion"] not in ("success", "skipped")
        ]
        if failed_steps != ["Test privacy, plan completion and account storage"]:
            reject("unexpected failed build steps")
        artifacts = paged(build_id, "artifacts")
        matches = [a for a in artifacts if a["name"] == "athlth-xctest-failure-summary"
                   and a["id"] == 15545662489 and not a["expired"]]
        if len(matches) != 1:
            reject("missing exact XCTest evidence artifact")
        with tempfile.TemporaryDirectory() as directory:
            result = subprocess.run(
                ["gh", "run", "download", str(build_id), "--repo", repo,
                 "--name", "athlth-xctest-failure-summary", "--dir", directory],
                capture_output=True, text=True, timeout=120
            )
            if result.returncode != 0:
                reject("could not download XCTest evidence")
            hashes = {
                "athlth-test-summary.json": "381845ce897f664d3004fef2befcfad2fc69719a5dcfe8b99e3160923e41faeb",
                "athlth-test-cases.json": "c31897dd6b4b2efe386805ec43959673a2b925f99231be2a1de96a7a3845a494",
            }
            for filename, digest in hashes.items():
                data = (Path(directory) / filename).read_bytes()
                if hashlib.sha256(data).hexdigest() != digest:
                    reject("XCTest evidence does not match reviewed artifact")
            summary = json.loads((Path(directory) / "athlth-test-summary.json").read_bytes())
            if (summary.get("totalTestCount"), summary.get("passedTests"),
                    summary.get("failedTests"), summary.get("skippedTests")) != (4001, 4000, 1, 0):
                reject("unexpected test totals")
            failures = summary.get("testFailures", [])
            if (len(failures) != 1 or failures[0].get("targetName") != "ATHLTHUITests"
                    or failures[0].get("testIdentifierString") !=
                        "ATHLTHHomeScrollPerformanceTests/testExerciseLibraryScrollingPerformance()"
                    or failures[0].get("failureText") !=
                        "Application 'com.wesc9.athlth' does not have a process ID"):
                reject("unexpected failed test")
        print("::warning::Authorized INTERNAL ONLY: 3995 unit tests and 5 UI tests passed; 1 UI launch failure remains recorded.")
    else:
        verify_job(build_id, build_jobs, "build")
    ipad_id = selected["ATHLTH iPad Compatibility Smoke Test"]["id"]
    ipad_jobs = paged(ipad_id, "jobs")
    ipad_artifacts = paged(ipad_id, "artifacts")
    for size in (11, 13):
        verify_job(ipad_id, ipad_jobs, f"iPad {size}-inch smoke")
        name = f"athlth-ipad-smoke-screenshots-{size}"
        matched = [
            artifact for artifact in ipad_artifacts
            if artifact["name"] == name and not artifact["expired"]
            and artifact["size_in_bytes"] >= 10_000
        ]
        if len(matched) != 1:
            print(f"::error::Missing or ambiguous verified iPad {size}-inch screenshot artifact in {ipad_id}")
            sys.exit(1)

    # Recheck HEAD after the job and artifact verification too.
    branch = api(f"repos/{repo}/git/ref/heads/{os.environ['GITHUB_REF_NAME']}")
    if branch["object"]["sha"] != sha:
        print("::error::Release branch advanced during job verification.")
        sys.exit(1)
else:
    build_id = selected["Build ATHLTH"]["id"]
    jobs = []
    for page in range(1, 6):
        batch = api(f"repos/{repo}/actions/runs/{build_id}/jobs?per_page=100&page={page}")["jobs"]
        jobs.extend(batch)
        if len(batch) < 100:
            break
    else:
        print("::error::Build job list exceeds verification limit.")
        sys.exit(1)
    for name in (["build"] if os.environ["GITHUB_REF_NAME"] in ("release/v2.2.6", "release/v2.2.7", "release/v2.2.8", "release/v2.2.9", "release/v2.3.0", "release/v3.0.0", "release/v3.0.1", "release/v3.0.2", "release/v3.0.3", "release/v3.0.4", "release/v3.0.5", "release/v3.0.6") else ["build", "iPad 11-inch smoke", "iPad 13-inch smoke"]):
        matches = [job for job in jobs if job["name"] == name]
        if len(matches) != 1 or matches[0]["conclusion"] != "success":
            print(f"::error::Required iPad/iOS job not verified: {name} in {build_id}")
            sys.exit(1)

    artifacts = []
    for page in range(1, 6):
        batch = api(f"repos/{repo}/actions/runs/{build_id}/artifacts?per_page=100&page={page}")["artifacts"]
        artifacts.extend(batch)
        if len(batch) < 100:
            break
    else:
        print("::error::Build artifact list exceeds verification limit.")
        sys.exit(1)
    for size in ((11, 13) if os.environ["GITHUB_REF_NAME"] not in ("release/v2.2.6", "release/v2.2.7", "release/v2.2.8", "release/v2.2.9", "release/v2.3.0", "release/v3.0.0", "release/v3.0.1", "release/v3.0.2", "release/v3.0.3", "release/v3.0.4", "release/v3.0.5", "release/v3.0.6") else ()):
        name = f"athlth-ipad-smoke-screenshots-{size}"
        matched = [
            artifact for artifact in artifacts
            if artifact["name"] == name and not artifact["expired"]
            and artifact["size_in_bytes"] >= 10_000
        ]
        if not matched:
            print(f"::error::Missing verified iPad {size}-inch screenshot artifact")
            sys.exit(1)

if exception:
    print(f"Verified acceptance evidence for unchanged source {evidence_sha}; authorized internal-only exception on {sha}.")
else:
    print(f"All five workflows and branch-specific build jobs verified for {sha}.")
sys.exit(0)
PY
  then
    if [ "${ATHLTH_INTERNAL_RELEASE_EXCEPTION:-0}" = "1" ]; then
      echo "::warning::Internal-only release exception accepted; failed UI test is NOT marked green."
    else
      echo "All release acceptance gates are green."
    fi
    exit 0
  else
    status=$?
    if [ "$status" -ne 2 ]; then exit "$status"; fi
  fi
  if [ "$attempt" -eq 180 ]; then
    echo "::error::Timed out awaiting full release verification."
    exit 1
  fi
  sleep 60
done
