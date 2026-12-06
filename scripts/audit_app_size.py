#!/usr/bin/env python3
"""Read-only size and cleanup audit. Source matches are hints, not proof of dead code."""
from __future__ import annotations

import argparse
from collections import defaultdict
import hashlib
import json
import pathlib
import plistlib
import re
import zipfile

IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp", ".heic", ".gif", ".pdf"}
SOURCE_ROOTS = ("ATHLTH", "Shared", "ATHLTHWidgets", "ATHLTHWatchApp", "ATHLTHWatchExtension", "ATHLTHWatchWidgets")


def files(root):
    return (p for p in root.rglob("*") if p.is_file() and not p.is_symlink())


def duplicate_images(root, paths):
    groups = defaultdict(list)
    for p in paths:
        if p.suffix.lower() in IMAGE_EXTENSIONS:
            groups[hashlib.sha256(p.read_bytes()).hexdigest()].append(p)
    return sorted(
        ({"bytes_per_file": g[0].stat().st_size,
          "redundant_bytes": (len(g) - 1) * g[0].stat().st_size,
          "paths": sorted(str(p.relative_to(root)) for p in g)}
         for g in groups.values() if len(g) > 1),
        key=lambda g: (-g["redundant_bytes"], g["paths"]),
    )


def source_audit(root):
    paths = [p for name in SOURCE_ROOTS for p in files(root / name)]
    swift = {p: p.read_text(encoding="utf-8") for p in paths if p.suffix == ".swift"}
    searchable = "\n".join(swift.values())
    candidates = []
    imports = defaultdict(int)
    for p, content in swift.items():
        for match in re.finditer(r"(?m)^\s*(?:@testable\s+)?import\s+(\w+)", content):
            imports[match[1]] += 1
        for match in re.finditer(r"(?m)^\s*private\s+(?:static\s+)?(?:func|var|let)\s+(\w+)", content):
            name = match[1]
            if len(re.findall(r"\b" + re.escape(name) + r"\b", content)) == 1:
                candidates.append({"file": str(p.relative_to(root)), "name": name,
                                   "line": content.count("\n", 0, match.start()) + 1})
    orphan_candidates = []
    for p in paths:
        if p.name == "Contents.json" and p.parent.suffix == ".imageset":
            name = p.parent.stem
            if name not in searchable:
                orphan_candidates.append(str(p.parent.relative_to(root)))
    duplicates = duplicate_images(root, paths)
    return {
        "source_swift_files": len(swift),
        "source_swift_bytes": sum(p.stat().st_size for p in swift),
        "duplicate_image_groups": duplicates,
        "redundant_source_image_bytes": sum(g["redundant_bytes"] for g in duplicates),
        "private_single_reference_candidates": candidates,
        "asset_names_without_literal_swift_reference": sorted(orphan_candidates),
        "swift_import_counts": dict(sorted(imports.items())),
        "notes": [
            "Identical source images can be required by separate targets or asset appearances.",
            "Single-reference declarations may be property wrappers, overrides, protocol or runtime entry points.",
            "Asset names may be constructed dynamically or referenced in data, UIKit or build scripts.",
            "Import counts are not a package link or dependency graph.",
            "No source is deleted automatically."
        ],
    }


def app_audit(app):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    executable = info["CFBundleExecutable"]
    totals = defaultdict(int)
    inventory = []
    for p in files(app):
        rel = p.relative_to(app)
        first = rel.parts[0]
        size = p.stat().st_size
        if first == executable:
            category = "main_executable"
        elif first == "Watch":
            category = "watch"
        elif first == "PlugIns":
            category = "extensions"
        elif first == "Frameworks":
            category = "frameworks"
        elif first == "ATHLTHExerciseArtwork.bundle":
            category = "original_exercise_artwork"
        elif first == "RepDBOffline.bundle":
            category = "repdb_offline"
        elif p.suffix == ".car":
            category = "compiled_asset_catalogs"
        else:
            category = "other"
        totals[category] += size
        inventory.append({"path": str(rel), "bytes": size})
    duplicates = duplicate_images(app, [p for p in files(app) if p.suffix.lower() in IMAGE_EXTENSIONS])
    return {
        "version": info.get("CFBundleShortVersionString"),
        "build": info.get("CFBundleVersion"),
        "logical_uncompressed_app_bytes": sum(totals.values()),
        "categories": dict(sorted(totals.items())),
        "largest_files": sorted(inventory, key=lambda x: (-x["bytes"], x["path"]))[:40],
        "loose_duplicate_images": duplicates,
        "notes": ["Logical bundle bytes exclude symlinks, device caches and user documents.",
                  "Simulator size is not an iPhone download or a thinned App Store installation.",
                  "Images inside Assets.car cannot be compared by this loose-file audit."]
    }


def ipa_audit(ipa):
    with zipfile.ZipFile(ipa) as z:
        entries = [x for x in z.infolist() if not x.is_dir() and x.filename.startswith("Payload/")]
        return {"exported_ipa_bytes": ipa.stat().st_size,
                "payload_uncompressed_bytes": sum(x.file_size for x in entries),
                "payload_compressed_entry_bytes": sum(x.compress_size for x in entries),
                "notes": ["Export size is not App Store device-specific download size."]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=pathlib.Path)
    parser.add_argument("--app", type=pathlib.Path)
    parser.add_argument("--ipa", type=pathlib.Path)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    args = parser.parse_args()
    report = {}
    if args.source:
        report["source"] = source_audit(args.source)
    if args.app:
        report["app"] = app_audit(args.app)
    if args.ipa:
        report["ipa"] = ipa_audit(args.ipa)
    if not report:
        parser.error("provide at least one source, app or IPA")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + "\n")
    if "app" in report:
        for key, value in report["app"]["categories"].items():
            print(f"{key}: {value / 1_000_000:.2f} MB")
        print(f"Total logical app: {report['app']['logical_uncompressed_app_bytes'] / 1_000_000:.2f} MB")
    if "ipa" in report:
        print(f"Exported IPA: {report['ipa']['exported_ipa_bytes'] / 1_000_000:.2f} MB")
    if "source" in report:
        print(f"Redundant source image bytes: {report['source']['redundant_source_image_bytes']}")
        print(f"Private review candidates: {len(report['source']['private_single_reference_candidates'])}")


if __name__ == "__main__":
    main()
