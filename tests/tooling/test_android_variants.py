import hashlib
from pathlib import Path
import struct
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from ci import android_variants as android
from ci import fallback_sources


class AndroidVariantTests(unittest.TestCase):
    @unittest.skipUnless(sys.platform.startswith("linux"), "Android exporter uses Linux libzstd")
    def test_signed_base_to_equal_content_downloads(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / "base.apk"
            staged = root / "staged"
            model = "assets/campus_q0/scenes/sample.glb.source"
            chunk = b"repeated image" * 100
            original = b"glTF" + chunk + b"geometry"
            digest = hashlib.sha256(chunk).digest()
            wrapper = fallback_sources.encode_original(original, [(4, len(chunk), digest)])
            (staged / model).parent.mkdir(parents=True)
            (staged / model).write_bytes(wrapper)
            (staged / "chunks").mkdir()
            (staged / "chunks" / (digest.hex() + ".bin")).write_bytes(chunk)
            codec = android.SceneCompressor()
            raw = b"geometry" * 512
            first, last = codec.encode(raw), codec.encode(b"")
            scene = b"RSCC" + struct.pack("<5I", 2, len(raw), len(raw), len(first), len(last)) + first + last + b"RSCC"
            with zipfile.ZipFile(source, "w") as apk:
                apk.writestr("META-INF/MANIFEST.MF", b"old signature")
                apk.writestr("META-INF/CERT.RSA", b"old signature")
                apk.writestr("META-INF/LICENSE", b"retained")
                apk.writestr("assets/" + model, original, zipfile.ZIP_DEFLATED)
                apk.writestr("assets/main.scn", scene)
                for name in ("resources.arsc", "lib/arm64-v8a/liba.so", "assets/level.ctex", "assets/data.json"):
                    apk.writestr(name, b"x" * 1024)
            with zipfile.ZipFile(source) as apk:
                expected_digest = android.logical_digest(apk)
            for profile in ("Low", "Ultra"):
                apk_file = root / (profile + ".apk")
                android.repack(source, apk_file, profile, staged if profile == "Low" else None)
                with zipfile.ZipFile(apk_file) as apk:
                    self.assertIsNone(apk.testzip())
                    self.assertEqual(android.logical_digest(apk), expected_digest)
                    android.verify_storage(apk, profile)
                    self.assertNotIn("META-INF/CERT.RSA", apk.namelist())
                    self.assertNotIn("META-INF/MANIFEST.MF", apk.namelist())
                    self.assertEqual(apk.read("META-INF/LICENSE"), b"retained")
                    self.assertEqual(apk.getinfo("assets/data.json").compress_type,
                                     zipfile.ZIP_DEFLATED if profile == "Low" else zipfile.ZIP_STORED)
                    for name in ("resources.arsc", "lib/arm64-v8a/liba.so", "assets/level.ctex", "assets/main.scn"):
                        self.assertEqual(apk.getinfo(name).compress_type, zipfile.ZIP_STORED)
                    encoded = apk.read("assets/" + model)
                    self.assertEqual(encoded.startswith(fallback_sources.MAGIC), profile == "Low")
                    self.assertEqual(fallback_sources.restore_original(encoded,
                        lambda name: apk.read(f"assets/{fallback_sources.CHUNKS}/{name}")), original)
                    compact = apk.read("assets/main.scn")
                    size, empty = struct.unpack_from("<II", compact, 16)
                    self.assertEqual(codec.decode(compact[24:24 + size], len(raw)), raw)
                    self.assertEqual(compact[24 + size:], last + b"RSCC")
                    self.assertEqual(empty, len(last))
                with zipfile.ZipFile(apk_file, "a") as apk:
                    apk.writestr("assets/unapproved", b"changed")
                    self.assertNotEqual(android.logical_digest(apk), expected_digest)
                    apk.writestr(f"assets/{fallback_sources.CHUNKS}/unused.bin", b"unused")
                    with self.assertRaisesRegex(ValueError, "Unreferenced"):
                        android.logical_digest(apk)
            for corrupt in (scene[:12], scene[:-5] + b"RSCC", scene + b"RSCC"):
                with self.assertRaises(ValueError):
                    codec.compact(corrupt)

    def test_cannot_relabel_deflated_zip_as_ultra(self):
        with tempfile.TemporaryDirectory() as temp:
            with zipfile.ZipFile(Path(temp) / "bad.apk", "w") as apk:
                apk.writestr("classes.dex", b"x" * 1024, zipfile.ZIP_DEFLATED)
                with self.assertRaises(ValueError):
                    android.verify_storage(apk, "Ultra")
