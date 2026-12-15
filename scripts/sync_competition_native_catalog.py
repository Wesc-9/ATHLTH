#!/usr/bin/env python3
"""Derive server-native exercise identities from the app's first-party seeds.
Never copy RepDB data, test fixtures or noncompetitive placeholders.
Run --write when adding a native exercise; CI rejects a stale manifest.
"""
import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SWIFT = ROOT / "ATHLTH/Exercises/ExerciseLibraryStore.swift"
EDGE = ROOT / "supabase/functions/register-competition-exercise/index.ts"
EXCLUDED = {
    "treadmill-walking", "incline-treadmill-running",
    "test-bodyweight-squat", "free-strength-training", "single-leg-balance",
}
PATTERN = r"const native: Record<string,string> = (\{[\s\S]*?\n\});"

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    text = SWIFT.read_text(encoding="utf-8")
    body = text.split("private static let nativeSeeds: [NativeExerciseSeed] = [", 1)[1].split("\n    ]", 1)[0]
    pairs = re.findall(r'\.init\(slug:\s*"([^"]+)",\s*name:\s*"([^"]+)"', body)
    assert pairs and len(dict(pairs)) == len(pairs), "Duplicate or missing native identity"
    assert EXCLUDED <= set(dict(pairs)), "Review retired exclusions"
    expected = {slug: name for slug, name in pairs if slug not in EXCLUDED}
    source = EDGE.read_text(encoding="utf-8")
    match = re.search(PATTERN, source)
    assert match, "Native manifest missing"
    if args.write:
        EDGE.write_text(source[:match.start(1)] + json.dumps(expected, ensure_ascii=False, indent=2)
                        + source[match.end(1):], encoding="utf-8")
    else:
        assert json.loads(match.group(1)) == expected, "Native competition catalog stale; run scripts/sync_competition_native_catalog.py --write"
    print(f"Verified {len(expected)} native competition identities from {len(pairs)} first-party seeds.")

if __name__ == "__main__":
    main()
