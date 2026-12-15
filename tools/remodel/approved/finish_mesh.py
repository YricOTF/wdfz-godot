"""Local GLB edits. Preserve animation channels, skeletons, UV seams and sharp normals."""

from io import BytesIO
from pathlib import Path

import numpy as np
from PIL import Image

from glbio import COMP, Glb
from relief import pack


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def ease(v):
    t = np.clip(v, 0, 1)
    return t * t * (3 - 2 * t)


def bell(x, center, radius):
    return np.exp(-(((x - center) / radius) ** 2))


def deform(part, warp):
    """Use the inverse transpose of the local warp on split loop normals."""
    p = part["POSITION"].astype(np.float64)
    moved = warp(p)
    changed = np.linalg.norm(moved - p, axis=1) > 1.0e-8
    if not np.any(changed):
        return
    q = p[changed]
    step = 1.0e-5
    jac = np.stack(
        [(warp(q + dv) - warp(q - dv)) / (2 * step) for dv in np.eye(3) * step], axis=2
    )
    if np.min(np.linalg.det(jac)) < 0.07:
        raise ValueError("Local inversion on " + part["material"])
    n = part["NORMAL"][changed]
    n = unit(np.linalg.solve(jac.transpose(0, 2, 1), n[:, :, None])[:, :, 0])
    part["NORMAL"][changed] = n
    if "TANGENT" in part:
        tangent = part["TANGENT"][changed, :3]
        u = np.einsum("ijk,ik->ij", jac, tangent)
        part["TANGENT"][changed, :3] = unit(
            u - n * np.sum(u * n, axis=1, keepdims=True)
        )
    part["POSITION"][changed] = moved[changed]


class Finish:
    def __init__(self, path):
        self.g = Glb(path)
        self.role = Path(path).stem
        self.doc = self.g.doc
        self.parts = [
            {k: (v.copy() if isinstance(v, np.ndarray) else v) for k, v in p.items()}
            for p in self.g.primitives()
        ]
        self.specs = [p for m in self.doc["meshes"] for p in m["primitives"]]
        self.mats = {m["name"]: m for m in self.doc["materials"]}
        self.changes = {}

    def by_name(self, name):
        return next(p for p in self.parts if p["material"] == name)

    def source(self, part):
        pbr = self.mats[part["material"]]["pbrMetallicRoughness"]
        tex = pbr.get("baseColorTexture")
        return self.doc["textures"][tex["index"]]["source"] if tex else None

    def write_image(self, index, rgb):
        original = Image.open(BytesIO(self.g.image_bytes(index)))
        data = BytesIO()
        image = Image.fromarray(np.clip(np.rint(rgb), 0, 255).astype("uint8"))
        if original.size != image.size:
            raise ValueError("Texture size changed")
        if original.format == "JPEG":
            image.format = "JPEG"
            image.quantization = original.quantization
            image.layer = original.layer
            image.save(data, "JPEG", quality="keep", optimize=True)
        else:
            if "A" in original.getbands():
                image.putalpha(original.getchannel("A"))
            image.save(data, "PNG")
        self.changes[self.doc["images"][index]["bufferView"]] = data.getvalue()

    def stream(self, index, values):
        a = self.doc["accessors"][index]
        view = a["bufferView"]
        stride = self.doc["bufferViews"][view].get("byteStride")
        width = np.dtype(COMP[a["componentType"]]).itemsize * values.shape[1]
        if a.get("byteOffset", 0) or stride not in (None, width):
            raise ValueError("Only tightly packed streams are supported")
        if not np.isfinite(values).all():
            raise ValueError("Nonfinite attribute")
        dtype = np.dtype(COMP[a["componentType"]])
        if a.get("normalized"):
            values = np.rint(np.clip(values, 0, 1) * np.iinfo(dtype).max)
        if np.issubdtype(dtype, np.integer) and (
            values.max() > np.iinfo(dtype).max or values.min() < 0
        ):
            raise ValueError("Integer overflow")
        raw = np.asarray(values, dtype=dtype)
        a["count"] = len(raw)
        for k, fn in (("min", np.min), ("max", np.max)):
            if k in a:
                a[k] = fn(raw, axis=0).tolist()
        self.changes[view] = raw.tobytes()

    def save(self, path):
        for orig, p, spec in zip(
            self.g.primitives(), self.parts, self.specs, strict=True
        ):
            if p["indices"].max() >= len(p["POSITION"]):
                raise ValueError("Bad indices")
            for k, i in spec["attributes"].items():
                if len(p[k]) != len(p["POSITION"]):
                    raise ValueError("Missing vertex attributes")
                if not np.array_equal(orig[k], p[k]):
                    self.stream(i, p[k])
            if not np.array_equal(orig["indices"], p["indices"]):
                self.stream(spec["indices"], p["indices"].reshape(-1, 1))
        pack(self.g, Path(path), self.changes)
