"""Compare the shipped rotation pass against its exact unmodified asset tree."""
import argparse
from io import BytesIO
from pathlib import Path

import numpy as np
from PIL import Image

from glbio import Glb

ROOTS = ("characters/approved", "campus/figures", "campus/hands", "campus/props",
         "campus/architecture", "campus/anomalies/falling", "campus/fx")


def area(part):
    a, b, c = part["POSITION"][part["indices"]].astype(float).transpose(1, 0, 2)
    return np.cross(b - a, c - a)


def widths(model):
    # A coarse whole-model collapse alarm. Local shape still needs the Godot turntable.
    vertices = np.concatenate([p["POSITION"][:, (0, 2)] for p in model])
    angles = np.deg2rad(np.arange(-90, 270, 15))
    return np.ptp(vertices @ np.stack((np.cos(angles), np.sin(angles))), axis=0)


def compare(before, after):
    if after.stat().st_size > before.stat().st_size:
        raise ValueError(f"byte budget exceeded: {after}")
    a, b = Glb(before), Glb(after)
    for key in ("meshes", "skins", "animations", "nodes", "materials", "textures", "images"):
        if a.doc.get(key) != b.doc.get(key):
            raise ValueError(f"changed {key}: {after}")
    for i in range(len(a.doc.get("images", []))):
        if "uri" in a.doc["images"][i]:  # Unchanged external texture link, checked above.
            continue
        with Image.open(BytesIO(a.image_bytes(i))) as old, Image.open(BytesIO(b.image_bytes(i))) as new:
            if old.size != new.size or old.mode != new.mode:
                raise ValueError(f"image layout: {after} #{i}")
    # Validate even data not referenced directly by a primitive (e.g. animations).
    mutable = {i for mesh in a.doc["meshes"] for part in mesh["primitives"]
               for k, i in part["attributes"].items() if k in ("POSITION", "NORMAL", "TANGENT")}
    for i, (left, right) in enumerate(zip(a.doc["accessors"], b.doc["accessors"], strict=True)):
        if any(left.get(k) != right.get(k) for k in ("count", "type", "normalized", "componentType")):
            raise ValueError(f"accessor layout: {after} #{i}")
        data = b.accessor(i)
        if not np.isfinite(data).all() or (i not in mutable and not np.array_equal(a.accessor(i), data)):
            raise ValueError(f"invalid or modified stream: {after} #{i}")
    source, result = a.primitives(), b.primitives()
    triangles = 0
    for src, dst in zip(source, result, strict=True):
        triangles += len(dst["indices"])
        prev, cur = area(src), area(dst)
        if np.any(((prev * cur).sum(axis=1) <= 0) & ((prev * prev).sum(axis=1) > 1e-24)):
            raise ValueError(f"collapsed or inverted triangles: {after} {src['material']}")
    old, new = widths(source), widths(result)
    ratio = np.min(new[old > 1e-6] / old[old > 1e-6])
    if ratio < .95:
        raise ValueError(f"check projected width: {after} {ratio:.3f}")
    print(f"{after.name:24} {len(result):3} surfaces {triangles:7} tris {ratio:6.3f} min width")
    return len(result), triangles, before.stat().st_size, after.stat().st_size


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    paths = sorted(p for root in ROOTS for p in (args.source / "assets" / root).rglob("*.glb"))
    if len(paths) != 86 or args.source.resolve() == args.output.resolve():
        parser.error("need all 86 baseline GLBs and a separate output directory")
    checks = [compare(p, args.output / p.relative_to(args.source)) for p in paths]
    surfaces, tris, before, after = np.sum(checks, axis=0)
    print(f"{len(checks)} GLBs, {surfaces} surfaces, {tris} triangles, {before} -> {after} bytes")
