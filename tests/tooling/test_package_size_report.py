import hashlib
import io
from pathlib import Path
import struct
import sys
import tempfile
import unittest
import warnings
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from ci import package_size_report


class PackageSizeReportTests(unittest.TestCase):
    def test_apk_comparison_requires_same_variant_and_signer(self):
        build = dict(engine="4.7.2", abi="arm64-v8a", debug=True, variant="Low", signing_certificate_sha256="1" * 64)
        base = dict(format="apk", build=build)
        for variant, signer in [("Less", "1"), ("Normal", "1"), ("Low", "2")]:
            candidate = dict(base, build=dict(build, variant=variant, signing_certificate_sha256=signer * 64))
            with self.assertRaisesRegex(ValueError, "signing"):
                package_size_report.compare_packages(base, candidate)

    def test_growth_budget_uses_the_larger_threshold(self):
        mib = 1024 ** 2
        for size, warning, blocking in [(100 * mib, 5 * mib, 15 * mib), (900 * mib, 9 * mib, 27 * mib)]:
            with self.subTest(size=size):
                self.assertEqual(package_size_report.growth_budget(size, warning)["status"], "within")
                self.assertEqual(package_size_report.growth_budget(size, warning + 1)["status"], "warning")
                self.assertEqual(package_size_report.growth_budget(size, blocking)["status"], "warning")
                self.assertEqual(package_size_report.growth_budget(size, blocking + 1)["status"], "blocked")
                self.assertEqual(package_size_report.growth_budget(size, -1)["status"], "within")
        with self.assertRaisesRegex(ValueError, "baseline"):
            package_size_report.growth_budget(0, 1)

    def test_shared_images_belong_to_the_fallback_budget(self):
        self.assertEqual(
            package_size_report.category("assets/assets/packed_fallback/abcd.bin"),
            "original_model_fallback",
        )

    def test_comparison_reports_growth_and_rejects_incompatible_builds(self):
        old = {
            "format": "apk", "build": {"engine": "4.7.2", "debug": False, "abi": "arm64-v8a"},
            "sha256": "old", "container_bytes": 31, "overhead_bytes": 10,
            "categories": {"fonts": {"stored_bytes": 20}, "other": {"stored_bytes": 1}},
            "stored_bytes_by_path": {"font.ttf": 20, "unused": 1},
        }
        new = {
            **old, "sha256": "new", "container_bytes": 42, "overhead_bytes": 12,
            "categories": {"fonts": {"stored_bytes": 30}},
            "stored_bytes_by_path": {"font.ttf": 30},
        }
        report = package_size_report.compare_packages(old, new)
        self.assertEqual(report["delta_bytes"], 11)
        self.assertEqual(report["growth_budget"]["status"], "within")
        self.assertEqual(report["overhead_delta_bytes"], 2)
        self.assertEqual(report["category_delta_bytes"], {"fonts": 10, "other": -1})
        self.assertEqual([row["delta_bytes"] for row in report["largest_path_changes"]], [10, -1])
        self.assertFalse(package_size_report.compare_packages(old, {k: v for k, v in new.items() if k != "stored_bytes_by_path"})["complete_path_inventory"])
        for kind, changed in [("apk", {"debug": True}), ("apk", {"engine": "4.7.1"}), ("ipa", {"platform": "ios"})]:
            with self.subTest(kind=kind, changed=changed), self.assertRaisesRegex(ValueError, "same platform"):
                package_size_report.compare_packages(old, {**new, "format": kind, "build": {**new["build"], **changed}})

    def test_apk_counts_physical_bytes_and_follows_typed_paths(self):
        with tempfile.TemporaryDirectory() as folder:
            apk = Path(folder) / "game.apk"
            image = struct.pack("<4sIII20xIHHII", b"GST2", 1, 8, 4, 0, 8, 4, 1, 30) + bytes(24)
            with zipfile.ZipFile(apk, "w", compression=zipfile.ZIP_DEFLATED) as archive:
                archive.writestr("assets/assets/campus_q1/copy.ctex", image)
                archive.writestr("assets/assets/campus_q3/copy.ctex", image)
                archive.writestr("assets/assets/characters/lin.glb.source", b"glTF")
                archive.writestr("assets/assets/campus_q3/copy.png.import",
                                 b'[remap]\ntype="CompressedTexture2D"\nuid="uid://fixture"\n'
                                 b'path.etc2="res://assets/campus_q3/copy.ctex"\0')
            digest = hashlib.sha256(apk.read_bytes()).hexdigest()
            report = package_size_report.audit_package(apk, {"bytes": apk.stat().st_size, "sha256": digest})
            self.assertEqual(report["overhead_bytes"] + report["stored_bytes"], apk.stat().st_size)
            self.assertEqual(report["exact_duplicate_groups"], 1)
            self.assertEqual(report["unresolved_import_targets"], 0)
            target, = report["imports"]["assets/campus_q3/copy.png.import"]
            self.assertEqual((target["format"], target["sha256"]), ("etc2", hashlib.sha256(image).hexdigest()))
            self.assertEqual(report["import_metadata"]["assets/campus_q3/copy.png.import"], {
                "source_path": "assets/campus_q3/copy.png", "type": "CompressedTexture2D", "uid": "uid://fixture",
            })
            header = report["texture_headers"]["assets/assets/campus_q3/copy.ctex"]
            self.assertEqual((header["encoding"], header["declared_image_format"]), ("image", "ETC2_RGB8"))
            self.assertEqual((header["image_size"], header["extra_mipmaps"]), ([8, 4], 1))
            self.assertEqual(header["sha256"], target["sha256"])
            self.assertEqual(report["quality_tiers"]["Q1"]["entries"], 1)
            self.assertEqual(report["categories"]["original_model_fallback"]["content_bytes"], 4)
            with self.assertRaisesRegex(ValueError, "build metadata"):
                package_size_report.audit_package(apk, {"bytes": apk.stat().st_size, "sha256": "0" * 64})

    def test_duplicate_paths_and_corrupt_zip_are_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            archive_path = Path(folder) / "bad.zip"
            with warnings.catch_warnings():
                warnings.simplefilter("ignore", UserWarning)
                with zipfile.ZipFile(archive_path, "w") as archive:
                    archive.writestr("same", b"first")
                    archive.writestr("same", b"second")
            with self.assertRaisesRegex(ValueError, "duplicate ZIP path"):
                package_size_report.audit_package(archive_path)
            with zipfile.ZipFile(archive_path, "w") as archive:
                archive.writestr("data", b"original")
            archive_path.write_bytes(archive_path.read_bytes().replace(b"original", b"modified", 1))
            with self.assertRaises(zipfile.BadZipFile):
                package_size_report.audit_package(archive_path)

    def test_pck_audits_different_container_and_detects_bad_data(self):
        name = b"assets/packed_textures/fixture.ctex\0"
        payload = b"texture"
        header = struct.pack("<4s5IQQ", b"GDPC", 4, 4, 7, 2, 2, 112, 128).ljust(112, b"\0")
        table = struct.pack("<II", 1, len(name)) + name + struct.pack(
            "<QQ16sI", 0, len(payload), hashlib.md5(payload, usedforsecurity=False).digest(), 0,
        )
        data = header + payload.ljust(16, b"\0") + table
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "game.zip"
            with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
                archive.writestr("game.pck", data)
            nested = package_size_report.audit_package(path)["nested_packs"]["game.pck"]
            self.assertEqual(nested["sha256"], hashlib.sha256(data).hexdigest())
            self.assertEqual(nested["container_bytes"], len(data))
        report = package_size_report.inspect_pck(io.BytesIO(data), len(data))
        self.assertEqual(report["optimizer_payload"]["unique_textures"], 1)
        self.assertEqual(report["unrecognized_texture_headers"], [name.rstrip(b"\0").decode()])
        self.assertEqual((report["format"], report["stored_bytes"]), ("pck", len(payload)))
        self.assertEqual(report["container_bytes"] - report["stored_bytes"], report["overhead_bytes"])
        with self.assertRaisesRegex(ValueError, "checksum"):
            corrupt = data.replace(payload, b"changed", 1)
            package_size_report.inspect_pck(io.BytesIO(corrupt), len(corrupt))
