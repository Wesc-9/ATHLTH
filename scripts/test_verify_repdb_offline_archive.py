import io
import json
import pathlib
import tempfile
import unittest
import zipfile

from prepare_repdb_offline import _prepare_archive, ORIGINAL_ARTWORK_ALIASES

from verify_repdb_offline_archive import verify


def webp(payload=b"test"):
    body = b"WEBP" + b"VP8 " + len(payload).to_bytes(4, "little") + payload
    return b"RIFF" + len(body).to_bytes(4, "little") + body


class ArchiveArtworkTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.app = pathlib.Path(self.temp.name) / "ATHLTH.app"
        self.source = pathlib.Path(self.temp.name) / "source"
        self.original = self.app / "ATHLTHExerciseArtwork.bundle"
        self.repdb = self.app / "RepDBOffline.bundle"
        for path in (self.source, self.original, self.repdb / "images/flat"):
            path.mkdir(parents=True)
        self.exercises = [
            {"id": f"exercise-{i}", "images": {"flat": {"main": "images/flat/shared.webp"}}}
            for i in range(400)
        ]
        self.exercises[0]["images"]["flat"]["main"] = "images/flat/replaced.webp"
        (self.repdb / "images/flat/shared.webp").write_bytes(webp())
        for root in (self.source, self.original):
            for position in ("start", "peak"):
                (root / f"exercise-0-{position}.webp").write_bytes(webp())
        self.write_catalog()

    def write_catalog(self):
        (self.repdb / "exercises.json").write_text(json.dumps({"exercises": self.exercises}))

    def test_complete_pair_replaces_old_image(self):
        self.assertEqual(verify(self.app, self.source), (400, 1, 1))

    def test_missing_archived_pair_fails_even_if_old_image_exists(self):
        (self.original / "exercise-0-peak.webp").unlink()
        (self.repdb / "images/flat/replaced.webp").write_bytes(webp())
        with self.assertRaisesRegex(ValueError, "Missing archived original"):
            verify(self.app, self.source)

    def test_changed_archived_pair_fails(self):
        (self.original / "exercise-0-peak.webp").write_bytes(webp(b"other"))
        with self.assertRaisesRegex(ValueError, "differs from source"):
            verify(self.app, self.source)

    def test_uncovered_shared_reference_cannot_be_omitted(self):
        self.exercises[1]["images"]["flat"]["main"] = "images/flat/replaced.webp"
        self.write_catalog()
        with self.assertRaisesRegex(ValueError, "Missing offline exercise art"):
            verify(self.app, self.source)

    def test_incomplete_source_pair_requires_old_image(self):
        (self.source / "exercise-0-peak.webp").unlink()
        with self.assertRaisesRegex(ValueError, "Missing offline exercise art"):
            verify(self.app, self.source)

    def test_invalid_archived_webp_fails(self):
        (self.original / "exercise-0-peak.webp").write_bytes(b"invalid")
        with self.assertRaisesRegex(ValueError, "invalid original WebP"):
            verify(self.app, self.source)

    def test_duplicate_artwork_pair_uses_one_offline_sequence(self):
        self.exercises[0]["id"] = "machine-calf-raise"
        self.write_catalog()
        for root in (self.source, self.original):
            for position in ("start", "mid", "peak"):
                (root / f"standing-calf-raise-{position}.webp").write_bytes(webp(position.encode()))
        self.assertEqual(verify(self.app, self.source), (400, 1, 1))
        (self.original / "standing-calf-raise-mid.webp").unlink()
        with self.assertRaisesRegex(ValueError, "Missing archived original artwork frame"):
            verify(self.app, self.source)

    def test_dedicated_machine_pair_takes_precedence(self):
        self.exercises[0]["id"] = "machine-calf-raise"
        self.write_catalog()
        for root in (self.source, self.original):
            for exercise in ("standing-calf-raise", "machine-calf-raise"):
                for position in ("start", "peak"):
                    (root / f"{exercise}-{position}.webp").write_bytes(webp(exercise.encode()))
        self.assertEqual(verify(self.app, self.source), (400, 1, 1))
        (self.original / "machine-calf-raise-peak.webp").unlink()
        with self.assertRaisesRegex(ValueError, "Missing archived original artwork pair"):
            verify(self.app, self.source)

    def test_reviewed_native_aliases_are_verified_in_final_archive(self):
        aliases = {key: value for key, value in ORIGINAL_ARTWORK_ALIASES.items()
                   if key != "machine-calf-raise"}
        self.assertEqual(len(aliases), 8)
        for i, (source_id, artwork_id) in enumerate(aliases.items()):
            self.exercises[i]["id"] = source_id
            for root in (self.source, self.original):
                for position in ("start", "mid", "peak"):
                    (root / f"{artwork_id}-{position}.webp").write_bytes(webp(position.encode()))
        self.write_catalog()
        self.assertEqual(verify(self.app, self.source), (400, 1, 8))
        (self.original / "athlth-skierg-mid.webp").unlink()
        with self.assertRaisesRegex(ValueError, "Missing archived original artwork frame"):
            verify(self.app, self.source)

    def test_builder_omits_only_covered_alias_images_and_preserves_shared_paths(self):
        # A realistic-sized fixture with unique paths keeps the coverage guard
        # meaningful. The snapshot JSON and exercise identity remain unchanged.
        exercises = [
            {"id": f"fixture-{i}", "images": {"flat": {
                "main": f"images/flat/fixture-{i}.webp"}}}
            for i in range(400)
        ]
        exercises[0]["id"] = "ski-erg"
        exercises[1]["id"] = "sled-push"
        exercises[2]["images"]["flat"]["main"] = exercises[1]["images"]["flat"]["main"]
        for artwork_id in ("athlth-skierg", "athlth-sled-push"):
            for position in ("start", "peak"):
                (self.source / f"{artwork_id}-{position}.webp").write_bytes(webp(position.encode()))
        payload = json.dumps({"exercises": exercises}).encode()
        archive = io.BytesIO()
        with zipfile.ZipFile(archive, "w") as z:
            z.writestr("exercises.json", payload)
            for path in {e["images"]["flat"]["main"] for e in exercises}:
                z.writestr(path, webp())
        raw, assets, count = _prepare_archive(archive.getvalue(), self.source)
        self.assertEqual(raw, payload)
        self.assertEqual(count, 400)
        self.assertNotIn("images/flat/fixture-0.webp", assets)
        self.assertIn("images/flat/fixture-1.webp", assets)
        (self.source / "athlth-skierg-peak.webp").unlink()
        _, assets, _ = _prepare_archive(archive.getvalue(), self.source)
        self.assertIn("images/flat/fixture-0.webp", assets)
