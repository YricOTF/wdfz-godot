from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from benchmarks import resource_inventory


class ResourceInventoryTests(unittest.TestCase):
    def test_paths_separate_literal_format_and_missing(self):
        names = {"assets/campus_q2/hall.glb", "assets/campus_qX/hall.glb", "assets/map.tres"}
        rows = resource_inventory.references(
            'load("res://assets/map.tres") "res://assets/campus_q%d/%s.glb" "res://assets/missing.png"', names)
        self.assertEqual(rows["literal"], ["assets/map.tres"])
        self.assertEqual(rows["patterns"], {"assets/campus_q%d/%s.glb": ["assets/campus_q2/hall.glb"]})
        self.assertEqual(rows["unresolved_literals"], ["assets/missing.png"])

    def test_residency_counts_unique_cached_paths_only(self):
        data = {"nodes": {"assets/a.glb": {}, "content/b.json": {}, "assets/c.png": {}},
                "unclassified": ["assets/a.glb", "assets/c.png"]}
        trace = {"tier": 0, "samples": [{"cached": ["assets/a.glb", "assets/export.res"]},
                                        {"cached": ["assets/a.glb", "content/b.json"]}]}
        report = resource_inventory.residency_audit(data, [trace, trace])
        self.assertEqual((report["observed_sources"], report["other"]), (2, 1))
        self.assertEqual((report["unclassified_observed"], report["unclassified_not_observed"]), (1, 1))
        self.assertNotIn("assets/", str(report))
        for values in [[], ["content/../secret"], ["user://slot.json"]]:
            with self.assertRaises(ValueError):
                resource_inventory.residency_audit(data, [{"tier": 1, "samples": [{"cached": values}]}])

    def test_export_only_is_not_a_runtime_consumer(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name, value in {
                "project.godot": "",
                "addons/package_optimizer/export_plugin.gd": 'const ROOT = "res://assets/"',
                "assets/unknown.tres": "",
                "content/color.gdshader": '#include "library.gdshaderinc"',
                "content/library.gdshaderinc": "",
            }.items():
                f = root / name
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_text(value, encoding="utf-8")
            graph = resource_inventory.inventory(root)
            self.assertIn("assets/unknown.tres", graph["unclassified"])
            self.assertEqual(graph["summary"]["literal"], 1)
            self.assertNotIn("content/library.gdshaderinc", graph["unclassified"])

    def test_external_gltf_image_preserves_uv_and_sampler(self):
        import json
        import struct
        document = {"images": [{"uri": "../textures/a.png"}],
                    "samplers": [{"wrapS": 10497}], "textures": [{"source": 0, "sampler": 0}],
                    "materials": [{"normalTexture": {"index": 0, "texCoord": 1}}]}
        payload = json.dumps(document).encode()
        data = struct.pack("<4sIII4s", b"glTF", 2, 20 + len(payload), len(payload), b"JSON") + payload
        index, target, uses = next(resource_inventory.glb_images(data))
        self.assertEqual((index, target), (0, "../textures/a.png"))
        self.assertEqual((uses[0]["slot"], uses[0]["uv"], uses[0]["sampler"]["wrapS"]), ("normalTexture", 1, 10497))
