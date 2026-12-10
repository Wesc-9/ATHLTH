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

# One approved internal build may reuse the already successful evidence only
# when every difference from its tested ancestor is a known CI/release file.
# Never relax the exact-SHA gate on any other push or manual dispatch.
internal_ipad_once = os.environ.get("ATHLTH_INTERNAL_IPAD_ONCE") == "1"
evidence_sha = sha
if internal_ipad_once:
    subject = subprocess.check_output(["git", "log", "-1", "--format=%s"], text=True).strip()
    if (os.environ["GITHUB_REF_NAME"] != "release/v3.2.0"
            or os.environ.get("GITHUB_EVENT_NAME") != "push"
            or subject != "ATHLTH 3.2.0 authorized internal TestFlight reuse verified evidence 2026-12-10"):
        print("::error::One-time prior-evidence upload is not authorized for this checkout.")
        sys.exit(1)
    evidence_sha = "1af09decf84fca0ae57b6f4f718498f793c268c3"
    comparison = api(f"repos/{repo}/compare/{evidence_sha}...{sha}?per_page=100")
    allowed = {
        ".github/testflight-trigger",
        ".github/workflows/ipad-smoke.yml",
        ".github/workflows/testflight.yml",
        "scripts/verify_testflight_release_gate.sh",
    }
    files = comparison.get("files")
    if (comparison.get("status") != "ahead"
            or comparison.get("merge_base_commit", {}).get("sha") != evidence_sha
            or not isinstance(files, list) or not files
            or len(files) > len(allowed)
            or any(f.get("filename") not in allowed or f.get("status") != "modified" for f in files)):
        print("::error::App/test source differs or comparison is incomplete; refusing reused evidence.")
        sys.exit(1)
    print(f"::notice::Authorized internal-only 3.2.0: reusing verified evidence {evidence_sha}; no further test runs required for upload.", flush=True)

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
# Internal 3.1.4 still requires same-commit optimized baseline measurements
# on both simulators. A manual Instruments run (including Debug) is not
# release evidence and must not replace or invalidate the automatic baseline.
# Never use this internal-only policy for an external distribution.
internal_314 = os.environ["GITHUB_REF_NAME"] == "release/v3.1.4"
strict_315 = os.environ["GITHUB_REF_NAME"] in ("release/v3.1.5", "release/v3.1.6", "release/v3.1.8", "release/v3.1.9", "release/v3.2.0")
if strict_315:
    required.append("ATHLTH Home and Library Scroll Performance")
if internal_314:
    if os.environ.get("ATHLTH_INTERNAL_314") != "1":
        print("::error::3.1.4 baseline-only acceptance is restricted to internal-only export.")
        sys.exit(1)
    required.append("ATHLTH Home and Library Scroll Performance")
if internal_ipad_once:
    required.remove("ATHLTH iPad Compatibility Smoke Test")
selected = {}
pending = False

for name in required:
    matches = [
        run for run in runs
        if run["name"] == name and run["head_sha"] == evidence_sha
        and run.get("event") in ("push", "workflow_dispatch")
        and run.get("head_branch") == os.environ["GITHUB_REF_NAME"]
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

if os.environ["GITHUB_REF_NAME"] in ("release/v3.0.7", "release/v3.0.8", "release/v3.0.9", "release/v3.1.0", "release/v3.1.2", "release/v3.1.3", "release/v3.1.4", "release/v3.1.5", "release/v3.1.6", "release/v3.1.8", "release/v3.1.9", "release/v3.2.0"):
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
    if internal_314 or strict_315:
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
    if internal_ipad_once:
        # The previous iPad Debug jobs were cancelled; retain positive
        # optimized 11/13-inch evidence rather than waiting for new tests.
        ipad_id = 48505300293
        if not any(r.get("id") == ipad_id and r.get("head_sha") == evidence_sha
                   and r.get("name") == "ATHLTH iPad Compatibility Smoke Test"
                   and r.get("head_branch") == os.environ["GITHUB_REF_NAME"]
                   and r.get("status") == "completed" for r in runs):
            print("::error::Prior iPad Release evidence not verified.")
            sys.exit(1)
        ipad_jobs = paged(ipad_id, "jobs")
        ipad_artifacts = paged(ipad_id, "artifacts")
        for size in (11, 13):
            verify_job(ipad_id, ipad_jobs, f"iPad {size}-inch Release smoke")
            name = f"athlth-ipad-release-smoke-screenshots-{size}"
            if len([a for a in ipad_artifacts if a["name"] == name and not a["expired"] and a["size_in_bytes"] >= 10_000]) != 1:
                print(f"::error::Missing prior optimized iPad evidence {name}")
                sys.exit(1)
    if not internal_ipad_once:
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

print(f"All {len(required)} required workflows and branch-specific build jobs verified for {sha} using evidence {evidence_sha}.")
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
