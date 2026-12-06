import pathlib
import plistlib
import tempfile
import unittest
import zipfile

from audit_app_size import app_audit, duplicate_images, ipa_audit, source_audit


class AppSizeAuditTests(unittest.TestCase):
    def test_duplicates_are_exact_and_counted_once_per_extra_file(self):
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            for name, data in [("a.jpg", b"same"), ("b.png", b"same"), ("c.webp", b"same"), ("d.jpg", b"else")]:
                (root / name).write_bytes(data)
            groups = duplicate_images(root, list(root.iterdir()))
            self.assertEqual(len(groups), 1)
            self.assertEqual(groups[0]["redundant_bytes"], 8)

    def test_bundle_categories_do_not_double_count_embedded_apps(self):
        with tempfile.TemporaryDirectory() as d:
            app = pathlib.Path(d)
            (app / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "ATHLTH"}))
            for name, data in [("ATHLTH", b"code"), ("Watch/ATHLTH.app/ATHLTH", b"watch"),
                               ("Watch/ATHLTH.app/PlugIns/W.appex/W", b"widget"),
                               ("PlugIns/I.appex/I", b"ios"), ("Assets.car", b"asset"),
                               ("RepDBOffline.bundle/image.webp", b"offline")]:
                p = app / name
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(data)
            (app / "linked").symlink_to(app / "ATHLTH")
            result = app_audit(app)
            self.assertEqual(result["categories"]["main_executable"], 4)
            self.assertEqual(result["categories"]["watch"], 11)
            self.assertEqual(result["categories"]["extensions"], 3)
            self.assertEqual(result["categories"]["repdb_offline"], 7)
            self.assertEqual(result["logical_uncompressed_app_bytes"], sum(result["categories"].values()))

    def test_source_audit_reports_candidates_without_modifying_source(self):
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            path = root / "ATHLTH" / "Sample.swift"
            path.parent.mkdir()
            content = "import SwiftUI\nprivate func old() {}\nprivate func current() {}\ncurrent()\n"
            path.write_text(content)
            result = source_audit(root)
            self.assertEqual([x["name"] for x in result["private_single_reference_candidates"]], ["old"])
            self.assertEqual(path.read_text(), content)

    def test_ipa_is_reported_separately(self):
        with tempfile.TemporaryDirectory() as d:
            ipa = pathlib.Path(d) / "app.ipa"
            with zipfile.ZipFile(ipa, "w") as z:
                z.writestr("Payload/A.app/A", b"binary")
                z.writestr("metadata", b"outside")
            result = ipa_audit(ipa)
            self.assertEqual(result["payload_uncompressed_bytes"], 6)
            self.assertEqual(result["exported_ipa_bytes"], ipa.stat().st_size)
