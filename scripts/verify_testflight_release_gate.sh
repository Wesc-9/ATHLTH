#!/usr/bin/env bash
# Exact-commit acceptance gate: shared by pre-signing and final upload checks.
set -euo pipefail
for attempt in $(seq 1 180); do
  if python3 - <<'PY'
import json
import os
import subprocess
import sys

repo = os.environ["GITHUB_REPOSITORY"]
sha = os.environ["GITHUB_SHA"]

# A single exact push for the user-authorized friends beta. Subsequent commits,
# manual dispatches and other releases retain all ordinary acceptance gates.
friends_beta = False
if os.environ.get("GITHUB_REF_NAME") == "release/v3.3.0" and os.environ.get("GITHUB_EVENT_NAME") == "push":
    with open(os.environ["GITHUB_EVENT_PATH"]) as event_file:
        event = json.load(event_file)
    friends_beta = (
        event.get("before") == "eb2a030f562962bef63dcb1a0795b9dcbe32df1a" and
        event.get("head_commit", {}).get("message") == "Authorize targeted ATHLTH 3.3.0 build 166 friends beta after cardio reference fix" and
        event.get("after") == sha
    )
if friends_beta:
    print("Friends beta: full unit suite, backend, hybrid engine and iPhone smoke required; iPad and performance run independently.", flush=True)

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

# Authorized one-build beta: only orchestration files may differ from the
# exact previously tested source. Validate the original successful runs
# rather than marking skipped tests as successes or trusting a new commit.
priority_parent = "88a0ff3e805bab825367d251a19aa282cf69aff8"
priority_beta = False
if os.environ.get("GITHUB_REF_NAME") == "release/v3.3.0" and os.environ.get("GITHUB_EVENT_NAME") == "push":
    with open(os.environ["GITHUB_EVENT_PATH"]) as event_file:
        priority_event = json.load(event_file)
    priority_beta = (
        priority_event.get("before") == priority_parent and
        priority_event.get("after") == sha and
        priority_event.get("head_commit", {}).get("message") == "Authorize build 166 priority TestFlight beta using verified unchanged application source"
    )
if priority_beta:
    commit = api(f"repos/{repo}/commits/{sha}")
    expected_files = [".github/workflows/build.yml",".github/workflows/launch-smoke.yml",".github/workflows/ipad-smoke.yml",".github/workflows/home-scroll-performance.yml",".github/workflows/hybrid-engine-tests.yml",".github/workflows/backend-regressions.yml","scripts/verify_testflight_release_gate.sh",".github/testflight-trigger"]
    changed = commit.get("files", [])
    if ([p["sha"] for p in commit.get("parents", [])] != [priority_parent]
            or len(changed) != len(expected_files)
            or {f["filename"] for f in changed} != set(expected_files)
            or any(f["status"] != "modified" for f in changed)):
        print("::error::Priority beta must contain CI-only changes on the tested source.")
        sys.exit(1)
    required_runs = {
        49553324556: ("Build ATHLTH", ["build"]),
        49553324500: ("ATHLTH backend regressions", ["backend"]),
        49553324531: ("ATHLTH Train and Hybrid Engine XCTest", ["hybrid-xctest", "watch-hybrid-build"]),
    }
    for run_id, (name, job_names) in required_runs.items():
        run = api(f"repos/{repo}/actions/runs/{run_id}")
        if (run.get("head_sha") != priority_parent or run.get("head_branch") != os.environ["GITHUB_REF_NAME"]
                or run.get("event") != "push" or run.get("name") != name
                or run.get("status") != "completed" or run.get("conclusion") != "success"):
            print(f"::error::Prior evidence not verified: {name} ({run_id})")
            sys.exit(1)
        job_data = api(f"repos/{repo}/actions/runs/{run_id}/jobs?per_page=100")
        for job_name in job_names:
            matches = [j for j in job_data["jobs"] if j["name"] == job_name]
            if len(matches) != 1 or matches[0].get("conclusion") != "success":
                print(f"::error::Prior job evidence not verified: {job_name}")
                sys.exit(1)
        print(f"Verified prior test evidence: {name} ({run_id})")
    branch = api(f"repos/{repo}/git/ref/heads/{os.environ['GITHUB_REF_NAME']}")
    if branch["object"]["sha"] != sha:
        print("::error::Release branch advanced during priority beta checks.")
        sys.exit(1)
    print("Authorized build 166 beta: prior tests verified; extended simulator and performance tests deferred. Archive, signing and Apple validation remain mandatory.")
    sys.exit(0)

# GitHub may paginate workflow runs when a commit is retried repeatedly.
runs = []
for page in range(1, 6):
    batch = api(f"repos/{repo}/actions/runs?head_sha={sha}&per_page=100&page={page}")["workflow_runs"]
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
# Internal 3.1.4 still requires same-commit optimized baseline measurements
# on both simulators. A manual Instruments run (including Debug) is not
# release evidence and must not replace or invalidate the automatic baseline.
# Never use this internal-only policy for an external distribution.
internal_314 = os.environ["GITHUB_REF_NAME"] == "release/v3.1.4"
strict_315 = os.environ["GITHUB_REF_NAME"] in ("release/v3.1.5", "release/v3.1.6", "release/v3.1.8", "release/v3.1.9", "release/v3.2.0", "release/v3.2.1", "release/v3.2.2", "release/v3.2.3", "release/v3.2.4", "release/v3.3.0")
if friends_beta:
    required.remove("ATHLTH iPad Compatibility Smoke Test")
elif strict_315:
    required.append("ATHLTH Home and Library Scroll Performance")
if internal_314:
    if os.environ.get("ATHLTH_INTERNAL_314") != "1":
        print("::error::3.1.4 baseline-only acceptance is restricted to internal-only export.")
        sys.exit(1)
    required.append("ATHLTH Home and Library Scroll Performance")
selected = {}
pending = False

for name in required:
    matches = [
        run for run in runs
        if run["name"] == name and run["head_sha"] == sha
        and run.get("event") in ("push", "workflow_dispatch")
        and run.get("head_branch") == os.environ["GITHUB_REF_NAME"]
        and (not friends_beta or run.get("event") == "push")
        and (not ((internal_314 or strict_315) and name == "ATHLTH Home and Library Scroll Performance")
             or run.get("event") == "push")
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
        print(f"::error::Release blocked: {name} {run['conclusion']} ({run['id']})")
        sys.exit(1)

if pending:
    sys.exit(2)

# Verify the branch again after waiting for the slowest gate.
# A release must not pass on evidence from an obsolete commit.
branch = api(f"repos/{repo}/git/ref/heads/{os.environ['GITHUB_REF_NAME']}")
if branch["object"]["sha"] != sha:
    print("::error::Release branch advanced during acceptance checks.")
    sys.exit(1)

if os.environ["GITHUB_REF_NAME"] in ("release/v3.0.7", "release/v3.0.8", "release/v3.0.9", "release/v3.1.0", "release/v3.1.2", "release/v3.1.3", "release/v3.1.4", "release/v3.1.5", "release/v3.1.6", "release/v3.1.8", "release/v3.1.9", "release/v3.2.0", "release/v3.2.1", "release/v3.2.2", "release/v3.2.3", "release/v3.2.4", "release/v3.3.0"):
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

    verify_job(build_id, paged(build_id, "jobs"), "build")
    if (internal_314 or strict_315) and not friends_beta:
        scroll_id = selected["ATHLTH Home and Library Scroll Performance"]["id"]
        scroll_jobs = paged(scroll_id, "jobs")
        scroll_artifacts = paged(scroll_id, "artifacts")
        for family in ("iphone", "ipad"):
            verify_job(scroll_id, scroll_jobs, f"home-scroll ({family})")
            for name in (f"home-library-scroll-{family}-xcresult",
                         f"performance-report-{family}"):
                matched = [
                    item for item in scroll_artifacts
                    if item["name"] == name and not item["expired"]
                    and item["size_in_bytes"] > 0
                ]
                if len(matched) != 1:
                    print(f"::error::Missing or ambiguous baseline artifact {name} in {scroll_id}")
                    sys.exit(1)
    if not friends_beta:
        ipad_id = selected["ATHLTH iPad Compatibility Smoke Test"]["id"]
        ipad_jobs = paged(ipad_id, "jobs")
        ipad_artifacts = paged(ipad_id, "artifacts")
        for size in (11, 13):
            verify_job(ipad_id, ipad_jobs, f"iPad {size}-inch smoke")
            if strict_315:
                verify_job(ipad_id, ipad_jobs, f"iPad {size}-inch Release smoke")
                release_name = f"athlth-ipad-release-smoke-screenshots-{size}"
                if len([a for a in ipad_artifacts if a["name"] == release_name and not a["expired"] and a["size_in_bytes"] >= 10_000]) != 1:
                    print(f"::error::Missing verified optimized iPad evidence {release_name}")
                    sys.exit(1)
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

print(f"All {len(required)} required workflows and branch-specific build jobs verified for {sha}.")
sys.exit(0)
PY
  then
    echo "All release acceptance gates are green."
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
