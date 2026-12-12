"""Read-only source and reference inventory for B03/B31/B34/B43. Requires Pillow for raster decoding.

The detailed graph is local audit data. A dynamic path match is a possible consumer,
never a proof of reachability, semantic equivalence, or permission to delete an asset.
"""
import argparse
from collections import defaultdict
import hashlib
import io
import json
import posixpath
from pathlib import Path
import re
import struct
import sys
from urllib.parse import unquote

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from ci.fallback_sources import image_spans

RASTERS = {".jpg", ".jpeg", ".png", ".webp"}
TEXT = {".tscn", ".tres", ".gd", ".gdshader", ".gdshaderinc", ".json", ".godot", ".cfg"}
RESOURCE = re.compile(r"""res://([\w./%+-]+)""")
TOKEN = re.compile(r"%[-+0-9.]*[sdiu]")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def canonical(value):
    return sha(json.dumps(value, sort_keys=True, separators=(",", ":")).encode())


def references(text, paths):
    direct, dynamic, unresolved = set(), {}, set()
    for name in sorted(set(RESOURCE.findall(text))):
        if name in paths:
            direct.add(name)
        elif TOKEN.search(name) or name.endswith("/"):
            pattern = re.escape(name)
            if name.endswith("/"):
                pattern += ".+"
            pattern = TOKEN.sub(lambda match: ".+" if match[0][-1] == "s" else "[0-9]+", pattern)
            expression = re.compile(pattern)
            dynamic[name] = sorted(path for path in paths if expression.fullmatch(path))
        elif Path(name).suffix and name.startswith(("assets/", "content/", "game/")):
            unresolved.add(name)
    return {"literal": sorted(direct), "patterns": dynamic, "unresolved_literals": sorted(unresolved)}


def import_options(path):
    source = path.with_name(path.name + ".import")
    if not source.is_file():
        return None
    text = source.read_text(encoding="utf-8")
    return {"platforms": sorted(re.findall(r"^path(?:\.([\w]+))?=", text, re.M)),
            "parameters": text.partition("[params]")[2].strip().splitlines()}


def image_signature(data):
    from PIL import Image
    with Image.open(io.BytesIO(data)) as image:
        rgba = image.convert("RGBA")
        info = image.info
        return {"format": image.format, "mode": image.mode, "size": list(image.size),
                "pixels_rgba8": sha(rgba.tobytes()), "alpha_range": list(rgba.getchannel("A").getextrema()),
                "icc": sha(info["icc_profile"]) if info.get("icc_profile") else None,
                "srgb": info.get("srgb"), "gamma": info.get("gamma"), "frames": getattr(image, "n_frames", 1)}


def glb_images(data):
    spans = set(image_spans(data))
    size, = struct.unpack_from("<I", data, 12)
    doc = json.loads(data[20:20 + size])
    slots = defaultdict(list)
    for index, material in enumerate(doc.get("materials", [])):
        for group in (material, material.get("pbrMetallicRoughness", {})):
            for role, binding in group.items():
                if not (role.endswith("Texture") and isinstance(binding, dict) and "index" in binding):
                    continue
                texture = doc["textures"][binding["index"]]
                if "source" not in texture:
                    continue
                sampler = doc["samplers"][texture["sampler"]] if "sampler" in texture else {}
                slots[texture["source"]].append({"material": index, "slot": role, "sampler": sampler,
                                                 "uv": binding.get("texCoord", 0), "binding": binding,
                                                 "alpha": material.get("alphaMode", "OPAQUE")})
    for index, image in enumerate(doc.get("images", [])):
        if "bufferView" not in image:
            yield index, image["uri"], slots[index]
            continue
        view = doc["bufferViews"][image["bufferView"]]
        start = 28 + size + view.get("byteOffset", 0)
        length = view["byteLength"]
        if (start, length) not in spans:
            raise ValueError("Unsupported external GLB image buffer")
        yield index, data[start:start + length], slots[index]


def inventory(root):
    sources = [p for folder in ("game", "assets", "content", "addons")
               for p in (root / folder).rglob("*") if p.is_file() and p.suffix not in (".uid", ".import", ".pyc", ".md")]
    sources += [root / "project.godot"]
    files = {p.relative_to(root).as_posix(): p for p in sources}
    nodes, textures, decoded = {}, {}, {}
    incoming, possible = set(), set()
    pixel_groups, raw_groups = defaultdict(list), defaultdict(list)

    def observe(key, image, uses):
        digest = sha(image)
        if digest not in decoded:
            if not image.startswith((b"\x89PNG", b"\xff\xd8", b"RIFF")):
                raise ValueError(f"Unsupported embedded texture {key}")
            decoded[digest] = image_signature(image)
        signature = decoded[digest]
        textures[key] = {"file": digest, "bytes": len(image), "usage": uses, **signature}
        raw_groups[digest].append(key)
        pixel_groups[canonical([signature["size"], signature["pixels_rgba8"]])].append(key)

    for key, path in sorted(files.items()):
        data = path.read_bytes()
        node = {"sha256": sha(data), "bytes": len(data)}
        params = import_options(path)
        if params is not None:
            node["import"] = params
        if path.suffix in TEXT:
            text = data.decode("utf-8-sig")
            refs = references(text, files)
            for include in re.findall(r'^\s*#include\s+"([^"]+)"', text, re.M):
                if not include.startswith("res://"):
                    relative = posixpath.normpath(posixpath.join(posixpath.dirname(key), include))
                    refs["literal" if relative in files else "unresolved_literals"].append(relative)
            # Export-tool directory scans must not mark every shipped asset as used.
            if not key.startswith("addons/package_optimizer/"):
                incoming.update(refs["literal"])
                for matches in refs["patterns"].values():
                    possible.update(matches)
            node.update(refs)
            node["structure"] = canonical(json.loads(text)) if path.suffix == ".json" else canonical(text.splitlines())
        elif path.suffix in RASTERS:
            observe(key, data, params)
            node["structure"] = canonical([textures[key]["pixels_rgba8"], textures[key]["size"], params])
        elif path.suffix == ".glb":
            size, = struct.unpack_from("<I", data, 12)
            node["structure"] = canonical(json.loads(data[20:20 + size]))
            for i, image, uses in glb_images(data):
                if isinstance(image, str):
                    if image.startswith("data:"):
                        raise ValueError(f"Unexpected data URI in {key}")
                    relative = posixpath.normpath(posixpath.join(posixpath.dirname(key), unquote(image)))
                    if relative not in files:
                        raise ValueError(f"Missing external image in {key}: {relative}")
                    incoming.add(relative)
                    node.setdefault("external_images", []).append({"target": relative, "usage": uses})
                else:
                    observe(f"{key}#{i}", image, uses)
        nodes[key] = node
    resources = {name for name in nodes if name.startswith(("assets/", "content/"))}
    duplicates = [names for names in raw_groups.values() if len(names) > 1]
    pixel_only = [group for group in pixel_groups.values() if len({textures[k]["file"] for k in group}) > 1]
    summary = {"files": len(nodes), "asset_and_content_files": len(resources),
               "literal": len(resources & incoming), "pattern_only": len((possible - incoming) & resources),
               "unclassified": len(resources - incoming - possible),
               "raster_sources": sum("#" not in name for name in textures),
               "external_glb_image_refs": sum(len(node.get("external_images", [])) for node in nodes.values()),
               "embedded": sum("#" in name for name in textures),
               "alpha_used": sum(t["alpha_range"][0] < 255 for t in textures.values()),
               "distinct_encoded_images": len(decoded), "same_bytes_groups": len(duplicates),
               "same_pixels_different_files_groups": len(pixel_only),
               "manifest_sha256": canonical({k: [v["sha256"], v.get("import")] for k, v in nodes.items()})}
    return {"summary": summary, "nodes": nodes, "images": textures,
            "unclassified": sorted(resources - incoming - possible),
            "same_bytes": duplicates, "same_pixels_different_files": pixel_only}


def residency_audit(inventory_data, traces):
    """Cross-reference observed reads without upgrading pattern matches to proof of use."""
    nodes = inventory_data["nodes"]
    sources = {name for name in nodes if name.startswith(("assets/", "content/"))}
    unclassified = set(inventory_data["unclassified"])
    observed, unknown = set(), set()
    counts = []
    for trace in traces:
        seen = set()
        if not trace["samples"] or trace["tier"] not in range(4):
            raise ValueError("expected a nonempty campus cache trace with a valid tier")
        for sample in trace["samples"]:
            for item in sample["cached"]:
                if not item.startswith(("assets/", "content/")) or ".." in item.split("/"):
                    raise ValueError("unexpected resource path in cache trace")
                seen.add(item)
        if not seen:
            raise ValueError("empty resource cache trace")
        observed.update(seen & sources)
        unknown.update(seen - sources)
        counts.append({"tier": trace["tier"], "stops": len(trace["samples"]),
                       "in_inventory": len(seen & sources), "other": len(seen - sources)})
    return {"traces": counts, "observed_sources": len(observed), "other": len(unknown),
            "unclassified_observed": len(observed & unclassified),
            "unclassified_not_observed": len(unclassified - observed)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--detail", type=Path, help="optional local graph, keep out of public build reports")
    parser.add_argument("--trace", type=Path, action="append",
                        help="private cache trace from campus_load.py --trace-resources (repeatable)")
    options = parser.parse_args()
    result = inventory(options.project)
    if options.trace:
        result["summary"]["residency"] = residency_audit(
            result, (json.loads(path.read_text(encoding="utf-8")) for path in options.trace))
    if options.detail:
        options.detail.write_text(json.dumps(result, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(result["summary"], indent=2))
