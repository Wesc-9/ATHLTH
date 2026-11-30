#!/usr/bin/env python3
"""Record an Instruments trace of ATHLTH on an explicitly selected device.

No installation, signing, account changes or TestFlight actions. Only use
synthetic/test accounts: traces may contain runtime details and signposts.
"""
import argparse
import datetime as dt
import json
import os
import pathlib
import signal
import subprocess
import sys
import xml.etree.ElementTree as ET

PROFILES = {
    "time-profiler": ("Time Profiler",),
    "hitches": ("Animation Hitches",),
    "swiftui": ("SwiftUI",),
    "allocations": ("Allocations",),
    "leaks": ("Leaks",),
    "energy": ("Power Profiler", "Energy Log"),
}

def invoke(args, timeout=60):
    return subprocess.run(["xcrun", "xctrace", *args], text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          timeout=timeout, check=False)

def record_trace(command, log, duration):
    """Allow xctrace to flush the trace instead of immediately SIGKILLing it.

    A timeout stays a failed measurement even when its partial trace exports.
    Only signal the process group created for this recorder.
    """
    with subprocess.Popen(["xcrun", "xctrace", *command], stdout=log,
                          stderr=subprocess.STDOUT, start_new_session=True) as process:
        try:
            return process.wait(timeout=duration + 30), "natural"
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGINT)
            except ProcessLookupError:
                pass
            try:
                return process.wait(timeout=60), "interrupted"
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(process.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                try:
                    return process.wait(timeout=10), "terminated"
                except subprocess.TimeoutExpired:
                    try:
                        os.killpg(process.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    return process.wait(), "killed"

def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True, help="Explicit xctrace device UDID")
    parser.add_argument("--profile", choices=PROFILES, required=True)
    parser.add_argument("--target-kind", choices=["simulator", "physical"], required=True)
    parser.add_argument("--seconds", type=int, default=60)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    parser.add_argument("--attach", default="ATHLTH", help="Running ATHLTH process name or PID")
    parser.add_argument("--all-processes", action="store_true",
                        help="System-wide trace; only use on dedicated test devices")
    parser.add_argument("--scenario", default="manual")
    args = parser.parse_args(argv)
    if not 5 <= args.seconds <= 600:
        parser.error("duration must be 5–600 seconds")
    args.output.mkdir(parents=True, exist_ok=False)
    meta = dict(profile=args.profile, target_kind=args.target_kind,
                scenario=args.scenario, duration_requested_seconds=args.seconds,
                started_utc=dt.datetime.now(dt.timezone.utc).isoformat(),
                status="not_started", commit=os.environ.get("GITHUB_SHA"), physical_refresh_verified=False,
                workload_verified=False)
    def save():
        (args.output / "metadata.json").write_text(json.dumps(meta, indent=2) + "\n")
    def fail(status, message, code=1):
        meta.update(status=status, message=message)
        save()
        print(message, file=sys.stderr)
        return code
    save()
    if args.target_kind == "simulator" and args.profile in {"swiftui", "energy"}:
        return fail("requires_physical_device", "This profile requires a physical-device run in ATHLTH.")
    try:
        available = invoke(["list", "templates"])
        (args.output / "templates.txt").write_text(available.stdout + available.stderr)
        if available.returncode:
            return fail("template_discovery_failed", "xctrace template discovery failed.")
        lines = {line.strip() for line in (available.stdout + "\n" + available.stderr).splitlines()}
        template = next((name for name in PROFILES[args.profile]
                         if name in lines or any(line.startswith(name + " (") for line in lines)), None)
        if template is None:
            return fail("template_unavailable", "Requested template unavailable; no substitute measurement recorded.")
        meta["template"] = template
        trace = args.output / "ATHLTH.trace"
        command = ["record", "--device", args.device, "--template", template,
                   "--time-limit", str(args.seconds) + "s", "--output", str(trace), "--no-prompt"]
        command += ["--all-processes"] if args.all_processes else ["--attach", args.attach]
        meta["status"] = "recording"
        meta["recording_started_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
        save()
        with (args.output / "record.log").open("w") as log:
            returncode, termination = record_trace(command, log, args.seconds)
        meta["recording_finished_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
        meta["record_returncode"] = returncode
        meta["record_termination"] = termination
        if not trace.exists():
            return fail("record_failed", "Instruments did not produce a trace; inspect record.log.")
        if returncode and termination == "natural":
            return fail("record_failed", "Instruments returned an error; inspect record.log.")
        # Preserve and attempt to export an interrupted trace for diagnosis,
        # but never classify it as a successful baseline.
        toc = invoke(["export", "--input", str(trace), "--toc"], timeout=120)
        (args.output / "trace-toc.xml").write_text(toc.stdout)
        (args.output / "export.log").write_text(toc.stderr)
        if toc.returncode:
            return fail("export_failed", "Trace exists but its table of contents could not be exported.")
        root = ET.fromstring(toc.stdout)
        tables = sorted({node.get("schema") for node in root.iter("table") if node.get("schema")})
        meta["table_schemas"] = tables
        if not tables:
            return fail("empty_trace", "Trace has no exported table schemas; no performance result inferred.")
        if termination != "natural":
            return fail("partial_trace_requires_analysis",
                        "Instruments exceeded its deadline; recovered trace may be incomplete.")
        meta["status"] = "trace_recorded_requires_analysis"
        save()
        return 0
    except (OSError, subprocess.TimeoutExpired, ValueError, ET.ParseError) as exc:
        return fail("tool_error", str(exc))

if __name__ == "__main__":
    raise SystemExit(main())
