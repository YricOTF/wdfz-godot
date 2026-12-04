"""Blender finishing pass for the reference cast. Keep the engine's named bindings and clips.

blender -b --factory-startup -t 2 --python-exit-code 1 -P tools/remodel/otherworld_blender.py -- \
  --input build/otherworld-base --output assets/campus/figures/otherworld --projects build/otherworld-projects
"""

import argparse
import json
import math
from pathlib import Path
import struct
import sys
from collections import defaultdict

import bpy
import bmesh
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

ROLES = (
    "patroller",
    "roam",
    "corridor",
    "teacher",
    "person",
    "sit",
    "perimeter",
    "mouthless",
    "wide",
    "offset",
    "hand",
)
FLOAT = 5126
COMPONENT = {5126: "<f4", 5123: "<u2", 5121: "u1", 5125: "<u4"}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def z_up(points):
    points = np.asarray(points)
    return points[..., [0, 2, 1]] * [1, -1, 1]


def y_up(points):
    points = np.asarray(points)
    return points[..., [0, 2, 1]] * [1, 1, -1]


class EngineGlb:
    """Rewrite sculpted surfaces without letting a second importer reinterpret rest poses or clips."""

    def __init__(self, path):
        raw = path.read_bytes()
        js = struct.unpack_from("<I", raw, 12)[0]
        self.doc = json.loads(raw[20 : 20 + js])
        self.data = bytearray(raw[28 + js :])
        self.role = path.stem
        self.landmarks = self.doc["nodes"][0].get("extras", {})
        self.guides = []
        self.stats = {"sculpted_vertices": 0, "curves": 0, "added_triangles": 0, "teeth": 0}

    def read(self, ix):
        a = self.doc["accessors"][ix]
        v = self.doc["bufferViews"][a["bufferView"]]
        return (
            np.frombuffer(
                self.data,
                dtype=COMPONENT[a["componentType"]],
                count=a["count"] * WIDTH[a["type"]],
                offset=v.get("byteOffset", 0) + a.get("byteOffset", 0),
            )
            .copy()
            .reshape(a["count"], WIDTH[a["type"]])
        )

    def write(self, index, values):
        a = self.doc["accessors"][index]
        v = self.doc["bufferViews"][a["bufferView"]]
        values = np.ascontiguousarray(values, dtype=COMPONENT[a["componentType"]])
        start = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        self.data[start : start + values.nbytes] = values.tobytes()
        if "min" in a:
            a["min"] = values.min(0).tolist()
            a["max"] = values.max(0).tolist()

    def add(self, values, typ, dtype=FLOAT, bounds=False):
        values = np.ascontiguousarray(values, dtype=COMPONENT[dtype]).reshape(-1, WIDTH[typ])
        doc = self.doc
        offset = len(self.data)
        self.data.extend(values.tobytes())
        self.data.extend(bytes(-len(self.data) % 4))
        view = len(doc["bufferViews"])
        doc["bufferViews"].append({"buffer": 0, "byteOffset": offset, "byteLength": values.nbytes})
        ix = len(doc["accessors"])
        a = {"bufferView": view, "componentType": dtype, "count": len(values), "type": typ}
        if bounds:
            a.update(min=values.min(0).tolist(), max=values.max(0).tolist())
        doc["accessors"].append(a)
        return ix

    def batch_surfaces(self):
        # Combine the ten separately sculpted strips into one draw per surface finish. Preserve
        # every original vertex channel, all four skin weights and each mouth blend shape.
        for mesh in self.doc["meshes"]:
            groups = defaultdict(list)
            for part in mesh["primitives"]:
                attrs = part["attributes"]
                if "TEXCOORD_0" not in attrs:
                    v = self.read(attrs["POSITION"])
                    uv = np.column_stack((v[:, 0] + v[:, 2] * 0.49, v[:, 1] + v[:, 2] * 0.29))
                    attrs["TEXCOORD_0"] = self.add(uv, "VEC2")
                key = (
                    part["material"],
                    tuple(sorted(attrs)),
                    tuple(tuple(sorted(t)) for t in part.get("targets", [])),
                )
                groups[key].append(part)
            merged = []
            for (mat, channels, shapes), rows in groups.items():
                if len(rows) == 1:
                    merged.append(rows[0])
                    continue
                attrs = {}
                total = 0
                faces = []
                for part in rows:
                    faces.append(self.read(part["indices"]).astype(np.uint32) + total)
                    total += self.doc["accessors"][part["attributes"]["POSITION"]]["count"]
                for channel in channels:
                    ids = [part["attributes"][channel] for part in rows]
                    acc = self.doc["accessors"][ids[0]]
                    attrs[channel] = self.add(
                        np.concatenate([self.read(ix) for ix in ids]),
                        acc["type"],
                        acc["componentType"],
                        channel == "POSITION",
                    )
                    if acc.get("normalized"):
                        self.doc["accessors"][attrs[channel]]["normalized"] = True
                new = {
                    "material": mat,
                    "attributes": attrs,
                    "indices": self.add(np.concatenate(faces), "SCALAR", 5123 if total < 65536 else 5125),
                }
                if shapes:
                    new["targets"] = [
                        {
                            channel: self.add(
                                np.concatenate([self.read(part["targets"][i][channel]) for part in rows]),
                                "VEC3",
                                bounds=True,
                            )
                            for channel in shape
                        }
                        for i, shape in enumerate(shapes)
                    ]
                merged.append(new)
            mesh["primitives"] = merged
        refs = []
        for mesh in self.doc["meshes"]:
            for prim in mesh["primitives"]:
                refs.append((prim, "indices"))
                refs.extend((prim["attributes"], key) for key in prim["attributes"])
                for shape in prim.get("targets", []):
                    refs.extend((shape, key) for key in shape)
        for skin in self.doc.get("skins", []):
            refs.append((skin, "inverseBindMatrices"))
        for anim in self.doc.get("animations", []):
            for sampler in anim.get("samplers", []):
                refs.extend([(sampler, "input"), (sampler, "output")])
        used = sorted({obj[key] for obj, key in refs})
        mapping = {ix: i for i, ix in enumerate(used)}
        for obj, key in refs:
            obj[key] = mapping[obj[key]]
        self.doc["accessors"] = [self.doc["accessors"][ix] for ix in used]
        views = self.doc["bufferViews"]
        objects = [*self.doc["accessors"], *self.doc.get("images", [])]
        used = sorted({o["bufferView"] for o in objects if "bufferView" in o})
        mapping = {ix: i for i, ix in enumerate(used)}
        binary = bytearray()
        for o in objects:
            if "bufferView" in o:
                o["bufferView"] = mapping[o["bufferView"]]
        for ix in used:
            v = views[ix]
            start = v.get("byteOffset", 0)
            length = v["byteLength"]
            v["byteOffset"] = len(binary)
            binary.extend(self.data[start : start + length])
            binary.extend(bytes(-len(binary) % 4))
        self.doc["bufferViews"] = [views[ix] for ix in used]
        self.data = binary

    def finish(self, path):
        self.batch_surfaces()
        self.doc["asset"]["generator"] = "WDFZ · Blender reference sculpture"
        self.doc["asset"].setdefault("extras", {})["blender_sculpt"] = self.stats
        self.doc["buffers"][0]["byteLength"] = len(self.data)
        js = json.dumps(self.doc, ensure_ascii=False, separators=(",", ":")).encode()
        js += b" " * (-len(js) % 4)
        out = (
            struct.pack("<4sII", b"glTF", 2, 28 + len(js) + len(self.data))
            + struct.pack("<I4s", len(js), b"JSON")
            + js
            + struct.pack("<I4s", len(self.data), b"BIN\0")
            + self.data
        )
        path.parent.mkdir(parents=True, exist_ok=True)
        if path.exists() and path.read_bytes() == out:
            return
        tmp = path.with_suffix(".writing")
        tmp.write_bytes(out)
        tmp.replace(path)

    def finish_material(self, name, rgb, rough, metal=0.0, opacity=1.0):
        for idx, mat in enumerate(self.doc["materials"]):
            if mat.get("name") == name:
                return idx
        base = np.asarray(rgb, float) / 255
        col = np.where(base <= 0.04045, base / 12.92, ((base + 0.055) / 1.055) ** 2.4).tolist()
        desc = {
            "name": name,
            "doubleSided": True,
            "pbrMetallicRoughness": {
                "baseColorFactor": [*col, opacity],
                "roughnessFactor": rough,
                "metallicFactor": metal,
            },
        }
        if opacity < 1:
            desc["alphaMode"] = "BLEND"
        self.doc["materials"].append(desc)
        return len(self.doc["materials"]) - 1


class Surface:
    def __init__(self, asset, mesh, part, layer):
        self.asset = asset
        self.mesh = mesh
        self.part = part
        self.layer = layer
        attrs = part["attributes"]
        self.pos = asset.read(attrs["POSITION"])
        self.base = self.pos.copy()
        self.normal = asset.read(attrs["NORMAL"])
        self.tri = asset.read(part["indices"]).reshape(-1, 3)
        self.bmesh = bmesh.new()
        verts = [self.bmesh.verts.new(p) for p in z_up(self.pos)]
        self.bmesh.verts.index_update()
        for face in self.tri:
            try:
                self.bmesh.faces.new([verts[i] for i in face])
            except ValueError:
                pass
        self.bmesh.normal_update()
        self.bmesh.verts.ensure_lookup_table()
        self.bvh = None
        self.kd = None

    def project(self, x, y, z_hint=0.0):
        # Rays from in front of the face terminate on the actual cheek, even at its steep outer edge.
        if self.bvh is None:
            self.bvh = BVHTree.FromBMesh(self.bmesh)
        hit = self.bvh.ray_cast(Vector((float(x), 1.0, float(y))), Vector((0, -1, 0)), 2.0)[0]
        if hit is None:
            return np.array((x, y, z_hint))
        return y_up(hit)

    def nearest(self, p):
        if self.kd is None:
            self.kd = KDTree(len(self.pos))
            for i, v in enumerate(self.pos):
                self.kd.insert(Vector(v), i)
            self.kd.balance()
        return self.kd.find(Vector(p))[1]

    def sculpt(self, delta):
        # Apply the local edit to a native Blender BMesh; preserve smooth shading across split UV seams.
        changed = np.linalg.norm(delta, axis=1) > 0.000001
        for i in np.flatnonzero(changed):
            self.bmesh.verts[int(i)].co += Vector(z_up(delta[i]))
        self.bmesh.normal_update()
        self.bvh = None
        self.pos = y_up(np.asarray([v.co[:] for v in self.bmesh.verts]))
        self.asset.stats["sculpted_vertices"] += int(changed.sum())
        recalced = y_up(np.asarray([v.normal[:] for v in self.bmesh.verts]))
        keep = np.linalg.norm(recalced, axis=1) > 0.5
        # Native topology can split one geometric vertex at its UV seam. Retain the source's smooth tangent frame there.
        normals = self.normal.copy()
        mix = (0.48 * changed.astype(float) * keep)[:, None]
        normals = normals * (1 - mix) + recalced * mix
        normals /= np.maximum(1e-12, np.linalg.norm(normals, axis=1, keepdims=True))
        a = self.part["attributes"]
        self.asset.write(a["POSITION"], self.pos)
        self.asset.write(a["NORMAL"], normals)

    def put_mesh(self, positions, triangles, material, name, replace=False):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(z_up(positions).tolist(), [], np.asarray(triangles).tolist())
        mesh.update()
        mesh.shade_smooth()
        self.put_blender(mesh, material, replace)
        bpy.data.meshes.remove(mesh)

    def put_blender(self, mesh, material, replace=False):
        # Every new tooth, thread or crease is evaluated by Blender before its triangles enter the game mesh.
        mesh.calc_loop_triangles()
        v = y_up(np.asarray([p.co[:] for p in mesh.vertices]))
        n = y_up(np.asarray([p.normal[:] for p in mesh.vertices]))
        f = np.asarray([p.vertices[:] for p in mesh.loop_triangles])
        if not len(f):
            return
        a = self.asset
        source = self.part["attributes"]
        attrs = {"POSITION": a.add(v, "VEC3", bounds=True), "NORMAL": a.add(n, "VEC3")}
        nearest = None
        if "JOINTS_0" in source or self.part.get("targets"):
            nearest = np.asarray([self.nearest(p) for p in v])
        if "JOINTS_0" in source:
            attrs["JOINTS_0"] = a.add(a.read(source["JOINTS_0"])[nearest], "VEC4", 5121)
            attrs["WEIGHTS_0"] = a.add(a.read(source["WEIGHTS_0"])[nearest], "VEC4")
        item = {
            "attributes": attrs,
            "material": material,
            "indices": a.add(f.ravel(), "SCALAR", 5123 if len(v) < 65536 else 5125),
        }
        if self.part.get("targets"):
            item["targets"] = [
                {"POSITION": a.add(a.read(target["POSITION"])[nearest], "VEC3", bounds=True)}
                for target in self.part["targets"]
            ]
        if replace:
            self.part.clear()
            self.part.update(item)
        else:
            self.mesh["primitives"].append(item)
        self.asset.stats["added_triangles"] += len(f)

    def curves(self, lines, material, name, radius):
        if not lines:
            return
        curve = native_curves(name, lines, radius)
        self.asset.guides.append((self.mesh["name"], name, lines, radius))
        ob = bpy.data.objects.new(name, curve)
        bpy.context.collection.objects.link(ob)
        dep = bpy.context.evaluated_depsgraph_get()
        result = ob.evaluated_get(dep)
        mesh = result.to_mesh()
        self.put_blender(mesh, material)
        result.to_mesh_clear()
        self.asset.stats["curves"] += len(lines)
        bpy.data.objects.remove(ob, do_unlink=True)
        bpy.data.curves.remove(curve)


def native_curves(name, lines, radius):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.resolution_u = 3
    curve.bevel_depth = radius
    curve.bevel_resolution = 1
    curve.use_fill_caps = True
    for points, radii in lines:
        spline = curve.splines.new("BEZIER")
        spline.bezier_points.add(len(points) - 1)
        spline.resolution_u = 3
        for bp, pos, width in zip(spline.bezier_points, z_up(points), radii):
            bp.co = pos
            bp.handle_left_type = "AUTO"
            bp.handle_right_type = "AUTO"
            bp.radius = width
    return curve


def face_sculpt(s, role, rng):
    a = s.asset
    lm = a.landmarks
    eye = np.asarray(lm["eye_midpoint"])
    mouth = np.asarray(lm["lip_midpoint"])
    half = lm["eye_half_spacing"]
    k = lm["anatomy_scale"]
    p = s.pos
    x, y, z = p.T
    dx = x - eye[0]
    ey = y - eye[1]
    front = np.clip((eye[2] + 0.018 - z) / 0.040, 0, 1)
    absolute = np.abs(dx)
    delta = np.zeros_like(p)
    # Lift the outer brow and push the inner brow down/in. The cheek and temple recede separately.
    os = np.exp(-(((absolute - half) / (0.024 * k)) ** 2) - ((ey + 0.003 * k) / (0.018 * k)) ** 2) * front
    ridge = (
        np.exp(-(((absolute - half * 0.81) / (0.025 * k)) ** 2) - ((ey - 0.015 * k) / (0.0085 * k)) ** 2)
        * front
    )
    heat = 1.0 if role in ("patroller", "teacher", "perimeter", "roam") else 0.82
    delta[:, 2] += 0.0041 * k * os * heat - 0.0046 * k * ridge * heat
    delta[:, 1] -= 0.005 * k * ridge * heat * np.clip((half * 1.3 - absolute) / half, 0, 1)
    cheek = (
        np.exp(-(((absolute - 0.052 * k) / (0.020 * k)) ** 2) - ((ey + 0.039 * k) / (0.026 * k)) ** 2)
        * front
    )
    delta[:, 2] += 0.0032 * k * cheek
    delta[:, 0] -= np.sign(dx) * 0.0027 * k * cheek
    bridge = np.exp(-((x / (0.012 * k)) ** 2) - ((ey + 0.019 * k) / (0.032 * k)) ** 2) * front
    if role == "teacher":
        delta[:, 2] -= bridge * 0.0051 * k
        delta[:, 1] -= bridge * 0.0019 * k
    elif role in ("perimeter", "roam"):
        delta[:, 0] += (0.0048 if role == "roam" else -0.0025) * k * bridge
        delta[:, 2] -= 0.0035 * k * ridge
    elif role in ("person", "sit"):
        snarl = (
            np.exp(-(((x + 0.023 * k) / (0.018 * k)) ** 2) - ((ey + 0.052 * k) / (0.017 * k)) ** 2) * front
        )
        delta[:, 1] += 0.0062 * k * snarl
        delta[:, 2] -= 0.0028 * k * snarl
    if role in ("roam", "wide", "perimeter", "person", "sit", "offset"):
        u = np.clip(x / (0.045 * k), -1.4, 1.4)
        w = (
            np.exp(-(((absolute - 0.035 * k) / (0.019 * k)) ** 2) - ((y - mouth[1]) / (0.016 * k)) ** 2)
            * front
        )
        delta[:, 1] += w * k * (0.0072 * np.maximum(-u, 0) - 0.0014 * u)
        delta[:, 0] += 0.0028 * k * w * np.sign(x)
    if role == "corridor":
        delta *= 0.20
    s.sculpt(delta)
    a.skin_bvh = BVHTree.FromBMesh(s.bmesh)
    if lm.get("lip_profile") and role != "patroller":
        model_lips(s, role, mouth, k)

    def line(coords, rad, bias=0.0006):
        out = []
        for xx, yy in coords:
            p = s.project(xx, yy, eye[2])
            p[2] -= bias * k
            out.append(p)
        return out, rad

    grooves = []
    rims = []
    creases = []
    if role != "corridor":
        for sign in (-1, 1):
            for j in range(3):
                cx = sign * half
                xs = np.linspace(0.007, 0.051, 9) * k * sign
                ys = (
                    eye[1]
                    + (0.011 + 0.0025 * j) * k
                    + (np.sin(np.linspace(0, np.pi, 9)) * 0.005 + np.linspace(-0.005, 0.006, 9)) * k
                )
                grooves.append(
                    line(list(zip(xs, ys)), [0.16, 0.51, 0.76, 1.0, 0.89, 0.71, 0.52, 0.31, 0.09], 0.00040)
                )
            xs = sign * np.linspace(0.018, 0.058, 9) * k
            ys = eye[1] - (0.010 + 0.005 * np.sin(np.linspace(0, math.pi, 9))) * k
            rims.append(
                line(list(zip(xs, ys)), [0.12, 0.55, 0.78, 1.0, 0.9, 0.70, 0.43, 0.27, 0.05], 0.0007)
            )
            if role in ("teacher", "patroller", "roam", "perimeter"):
                for j in range(2):
                    xs = sign * (0.045 + np.linspace(0.004, 0.020, 6)) * k
                    ys = eye[1] + (np.linspace(-0.003, -0.010 + j * 0.004, 6)) * k
                    grooves.append(line(list(zip(xs, ys)), [0.08, 0.6, 0.9, 0.68, 0.32, 0.08], 0.00035))
    # Dark branching cracks and the pale raised lip on only one edge. Their paths follow the cheek in profile.
    if role == "corridor":
        zones = [(-0.054, 0.036), (0.028, 0.029), (0.013, 0.049)]
    elif role == "patroller":
        zones = [(-0.051, 0.037), (0.052, 0.027), (0.019, 0.050)]
    elif role == "perimeter":
        zones = [(-0.046, -0.010), (0.058, -0.026), (0.040, 0.030)]
    else:
        zones = [(-0.054, 0.021), (0.050, 0.008), (-0.047, -0.019)]
    for n, (x0, y0) in enumerate(zones):
        x0 *= k
        y0 = eye[1] + y0 * k
        xs = [x0]
        ys = [y0]
        direction = 1 if x0 < 0 else -1
        for j in range(6):
            xs.append(xs[-1] + direction * rng.uniform(-0.0024, 0.0045) * k)
            ys.append(ys[-1] - rng.uniform(0.0027, 0.0068) * k)
        widths = [0.13, 0.56, 0.85, 1, 0.82, 0.68, 0.20]
        grooves.append(line(list(zip(xs, ys)), widths, 0.00065))
        rims.append(line([(xx + 0.00062 * k, yy + 0.0002 * k) for xx, yy in zip(xs, ys)], widths, 0.00055))
        for j in (2, 4):
            xx, yy = xs[j], ys[j]
            branch = [
                (xx, yy),
                (xx - direction * 0.004 * k, yy - 0.002 * k),
                (xx - direction * 0.007 * k, yy - 0.007 * k),
            ]
            grooves.append(line(branch, [0.72, 0.53, 0.05], 0.00056))
        if role == "corridor" or (role == "roam" and n == 0):
            # A physical flake curls away from the brow, exposing the darker underside.
            points = [
                s.project(xs[1], ys[1]),
                s.project(xs[3], ys[3]),
                s.project(xs[4] + direction * 0.009 * k, ys[4] - 0.002 * k),
                s.project(xs[2] + direction * 0.010 * k, ys[2] + 0.002 * k),
            ]
            points[1][2] -= 0.0038 * k
            points[2][2] -= 0.0022 * k
            points[0][2] -= 0.0006 * k
            points[3][2] -= 0.0008 * k
            s.put_mesh(
                points,
                [(0, 1, 2), (0, 2, 3)],
                a.finish_material("Lifted soot plate", (60, 61, 57), 0.79),
                "Detached brow flake",
            )
    muted = (79, 75, 72) if role not in ("roam", "corridor") else (37, 35, 35)
    frost = (133, 128, 120) if role not in ("roam", "corridor") else (66, 65, 59)
    s.curves(
        grooves,
        a.finish_material("Fissure edge", muted, 0.79),
        "Creases and fractured channels",
        0.00039 * k,
    )
    s.curves(
        rims, a.finish_material("Ash on lifted edges", frost, 0.64), "Raised epidermal rims", 0.00032 * k
    )
    if role in ("roam", "wide", "person", "sit", "perimeter", "offset"):
        halfwidth, arch, cant = lm["lip_profile"]
        width = halfwidth * k
        for sign in (-1, 1):
            xs = np.linspace(width * 0.78, width * 1.13, 7) * sign

            def mouth_y(xx):
                u = xx / width
                return mouth[1] + k * (arch * u * u + cant * u)

            points = []
            for i, xx in enumerate(xs):
                p = s.project(xx, mouth_y(xx) + 0.0017 * k * np.sin(i * 1.4), mouth[2])
                p[2] -= 0.0013 * k
                points.append(p)
            creases.append((points, [0.50, 0.86, 1.0, 0.70, 0.55, 0.29, 0.04]))
        s.curves(
            creases,
            a.finish_material("Split lip corners", (67, 51, 53) if role != "roam" else (49, 38, 32), 0.38),
            "Wet corners of mouth",
            0.0010 * k,
        )
    if role == "teacher":
        lens = a.finish_material("Clouded spectacle glass", (180, 188, 180), 0.20, 0, 0.105)
        for sign in (-1, 1):
            xs = sign * half
            ys = eye[1] - 0.002 * k + xs * 0.095
            vs = []
            fs = []
            for ring in range(5):
                t = max(0.003, ring / 4.0)
                for i in range(36):
                    ang = 2 * math.pi * i / 36
                    dx = np.sign(np.cos(ang)) * abs(np.cos(ang)) ** 0.75 * 0.0261 * k * t
                    dy = np.sign(np.sin(ang)) * abs(np.sin(ang)) ** 0.84 * 0.014 * k * t
                    # A continuous lens, with a slight cylindrical prescription and a crooked frame.
                    zz = eye[2] - 0.025 * k + 0.17 * abs(dx) + 0.0018 * k * t * t
                    vs.append([xs + dx, ys + dy + dx * 0.094, zz])
            for ring in range(4):
                for i in range(36):
                    o = ring * 36 + i
                    n = ring * 36 + (i + 1) % 36
                    fs.extend(((o, n, o + 36), (n, n + 36, o + 36)))
            s.put_mesh(vs, fs, lens, "Curved spectacle lens")


def model_lips(s, role, mouth, k):
    halfwidth, arch, cant = s.asset.landmarks["lip_profile"]
    # The two lips roll back into the real facial skin. Fissures at the inner edge
    # expose parts of the biting surface while the outer edge keeps the wearer's complexion.
    width = halfwidth * k
    large = role in ("roam", "wide")
    gap = (0.0046 if large else 0.00145 if role == "offset" else 0.0026) * k
    texcoords = s.asset.read(s.part["attributes"]["TEXCOORD_0"])
    for sign in (-1, 1):
        points, faces, tint, shade_mix = [], [], [], []
        for i, u in enumerate(np.linspace(-1, 1, 65)):
            x = u * width
            y = mouth[1] + k * (arch * u * u + cant * u)
            taper = max(0.025, 1.0 - u * u) ** 0.64
            # Grooves inside the wound interrupt the smooth sweep of the lip.
            notch = (0.00065 * np.sin(u * 20 + 0.56) + 0.00034 * np.sin(u * 43 + 1.7)) * k
            cupid = (
                0.0018 * (np.exp(-(((abs(u) - 0.27) / 0.16) ** 2)) - 0.55 * np.exp(-((u / 0.15) ** 2)))
                if sign > 0
                else 0.0
            )
            edge = y + (sign * gap + notch) * taper
            z = mouth[2] + k * 0.0163 * (x / (0.0368 * k)) ** 2
            material_tones = ((0.77, 0.62, 0.64), (0.90, 0.76, 0.77), (0.98, 0.92, 0.92), (1, 1, 1))
            for j, t in enumerate((0.0, 0.23, 0.60, 1.0)):
                yy = edge + sign * k * (0.0057 if sign > 0 else 0.0066) * t * taper + k * cupid * t
                hit = s.project(x, yy, z)[2]
                exterior = hit if z - 0.008 * k <= hit <= z + 0.012 * k else z
                # A chamfer on the turned-in wet edge and a soft convex roll into the skin.
                zz = (z - 0.0036 * k) * (1 - t) + (exterior - 0.00025 * k) * t
                zz -= (0.0016 * k * np.sin(np.pi * t) + 0.00026 * k * np.sin(29 * u)) * taper
                points.append([x, yy, zz])
                tint.append(np.array(material_tones[j]) * (0.993 + 0.007 * np.sin(33 * u + j * 0.6)))
                shade_mix.append(0.35 + 0.57 * t)
            if i:
                start = 4 * i
                for j in range(3):
                    quad = [start - 4 + j, start + j, start + j + 1, start - 3 + j]
                    if sign > 0:
                        quad.reverse()
                    faces.extend([(quad[0], quad[1], quad[2]), (quad[2], quad[3], quad[0])])
        s.put_mesh(
            points, faces, s.part["material"], "Chapped upper lip" if sign > 0 else "Split lower lip"
        )
        # Borrow the local cheek UV and tangent frame at the seam. This keeps the
        # outer rim continuous with the particular pupil's complexion in flashlight and studio lighting.
        attrs = s.mesh["primitives"][-1]["attributes"]
        nearest = [s.nearest(p) for p in points]
        attrs["TEXCOORD_0"] = s.asset.add(texcoords[nearest], "VEC2")
        attrs["COLOR_0"] = s.asset.add(tint, "VEC3")
        blend = np.asarray(shade_mix)[:, None]
        normals = (1 - blend) * s.asset.read(attrs["NORMAL"]) + blend * s.normal[nearest]
        normals /= np.maximum(1e-9, np.linalg.norm(normals, axis=1, keepdims=True))
        s.asset.write(attrs["NORMAL"], normals)


def tailor(s, role):
    p = s.pos
    x, y, z = p.T
    delta = np.zeros_like(p)
    if s.layer == "Split wool coat":
        a = np.arctan2(x, -z)
        hem = np.min(y)
        v = np.clip((y - hem) / 0.72, 0, 1)
        channel = 0.0036 * np.sin(a * 13 + 0.75 * y) + 0.0021 * np.sin(a * 21 - 1.2 * y)
        delta[:, 0] = np.sin(a) * channel * (1 - 0.62 * v)
        delta[:, 2] = -np.cos(a) * channel * (1 - 0.62 * v)
        delta[:, 1] = 0.0017 * np.cos(a * 9) * np.exp(-(((y - hem) / 0.034) ** 2))
    else:
        # Broken-in cloth folds bunch at the waist and elbow; the compression falls away at the shoulder.
        sleeve = np.clip((abs(x) - 0.135) / 0.073, 0, 1) * np.exp(-(((y - 1.07) / 0.125) ** 2))
        flank = np.exp(-(((y - 0.96) / 0.089) ** 2)) * np.clip((abs(x) - 0.045) / 0.13, 0, 1)
        amount = (0.0017 * np.sin(116 * y + 17 * abs(x)) + 0.0010 * np.cos(158 * y - 19 * z)) * (
            sleeve + flank
        )
        delta[:, 0] = np.sign(x) * amount
        delta[:, 2] = np.sign(z) * amount * 0.65
    s.sculpt(delta)


def wrap(s, index, rng):
    role = s.asset
    lm = role.landmarks
    mouth = np.array(lm["lip_midpoint"])
    k = lm["anatomy_scale"]
    p = s.pos
    x, y, z = p.T
    front = np.clip((-0.021 - z) / 0.067, 0, 1)
    delta = np.zeros_like(p)
    theta = np.arctan2(x, -z - 0.020)
    delta[:, 1] = (
        (0.0045 * np.sin(theta * 3 + index * 0.62) + 0.0036 * np.sin(theta * 7 - index * 0.92)) * front * k
    )
    delta[:, 2] = -(0.0009 + 0.0008 * np.cos(theta * 9 + index * 0.82)) * front * k
    s.sculpt(delta)
    uv = role.read(s.part["attributes"]["TEXCOORD_0"])
    seams = []
    fluff = []
    for rim in (uv[:, 1].min(), uv[:, 1].max()):
        inds = np.flatnonzero(abs(uv[:, 1] - rim) < 0.0001)
        inds = inds[np.argsort(uv[inds, 0])]
        inds = inds[np.r_[True, np.diff(uv[inds, 0]) > 0.0001]]
        for chunk in np.array_split(inds, 5):
            if len(chunk) < 3:
                continue
            sample = s.pos[chunk[::2]].copy()
            sample[:, 2] -= 0.00035 * k
            seams.append((sample, np.r_[0.45, np.ones(max(0, len(sample) - 2)), 0.45]))
        possible = inds[s.pos[inds, 2] < -0.044]
        if not len(possible):
            continue
        for _ in range(8):
            root = s.pos[rng.choice(possible)]
            dx = rng.uniform(-0.004, 0.005) * k
            dy = rng.uniform(0.003, 0.013) * k
            fluff.append(
                (
                    [root, root + [dx * 0.4, -dy * 0.40, -0.0014 * k], root + [dx, -dy, 0.0019 * k]],
                    [0.72, 0.68, 0.07],
                )
            )
    s.curves(
        seams,
        role.finish_material("Rolled gauze selvedge", (110, 104, 92), 0.86),
        "Rolled frayed selvedge",
        0.00049 * k,
    )
    s.curves(
        fluff,
        role.finish_material("Loose linen fibres", (128, 120, 103), 0.87),
        "Loose linen threads",
        0.00034 * k,
    )


def enamel(s, role, rng):
    # The guide mesh marks tooth positions. Make tapered solids with rounded cutting edges and a convex labial face.
    p = s.pos
    k = s.asset.landmarks["anatomy_scale"]
    groups = list(range(len(p)))

    def root(i):
        while i != groups[i]:
            groups[i] = groups[groups[i]]
            i = groups[i]
        return i

    for tri in s.tri:
        for v in tri[1:]:
            groups[root(int(v))] = root(int(tri[0]))
    islands = defaultdict(list)
    for i in range(len(p)):
        islands[root(i)].append(i)
    bm = bmesh.new()
    for idx, ids in enumerate(sorted(islands.values(), key=lambda ids: p[ids, 0].mean())):
        old = p[ids]
        c = old.mean(0)
        w = max(0.00145 * k, (old[:, 0].max() - old[:, 0].min()) * 0.47)
        h = max(
            0.0012 * k, (old[:, 1].max() - old[:, 1].min()) * (0.47 if role in ("roam", "wide") else 0.37)
        )
        d = 0.00100 * k
        mouth = np.array(s.asset.landmarks["lip_midpoint"])
        curve = mouth[2] + k * 0.0163 * (c[0] / (0.0368 * k)) ** 2
        c[2] = curve - 0.0027 * k
        created = bmesh.ops.create_cube(bm, size=2)["verts"]
        edges = {edge for v in created for edge in v.link_edges}
        roll = rng.uniform(-0.1, 0.1)
        rc = math.cos(roll)
        rs = math.sin(roll)
        for v in created:
            xx, yy, zz = y_up(v.co)
            xx *= w * (0.85 if yy < 0 else 1.0)
            yy *= h
            v.co = Vector(
                z_up(
                    c + np.array([rc * xx - rs * yy, rs * xx + rc * yy, zz * d + 0.00013 * k * abs(xx) / w])
                )
            )
        bmesh.ops.bevel(bm, geom=list(edges), offset=0.00046 * k, segments=2, affect="EDGES", profile=0.55)
    bm.normal_update()
    mesh = bpy.data.meshes.new("Uneven rounded incisors")
    bm.to_mesh(mesh)
    mesh.shade_smooth()
    bm.free()
    desc = s.asset.doc["materials"][s.part["material"]]["pbrMetallicRoughness"]
    desc.update(
        baseColorFactor=[0.24, 0.182, 0.103, 1] if role == "roam" else [0.34, 0.303, 0.244, 1],
        roughnessFactor=0.35,
        metallicFactor=0,
    )
    s.put_blender(mesh, s.part["material"], True)
    s.asset.stats["teeth"] += len(islands)
    bpy.data.meshes.remove(mesh)


def groom(s, role, rng):
    lm = s.asset.landmarks
    k = lm["anatomy_scale"]
    eye = np.asarray(lm["eye_midpoint"])
    p = s.pos
    x, y, z = p.T
    a = np.arctan2(x, -(z - eye[2] - 0.060 * k))
    front = np.clip((-z - 0.03) / 0.053, 0, 1)
    top = p[:, 1].max()
    fringe = np.clip((eye[1] + 0.052 * k - y) / (0.066 * k), 0, 1) * front
    delta = np.zeros_like(p)
    wave = np.sin(a * 12 + 39 * y)
    delta[:, 0] = wave * 0.002 * k * fringe
    delta[:, 2] = -0.0015 * k * fringe
    side = np.clip(abs(x) / (0.068 * k), 0, 1)
    delta[:, 1] = (
        fringe * (0.021 * np.exp(-((x / (0.028 * k)) ** 2)) - side * 0.003) * k
        if role in ("person", "sit", "mouthless", "wide", "offset")
        else 0.0035 * k * fringe * front
    )
    delta[:, 1] *= np.clip((top - y) / 0.011, 0, 1)
    s.sculpt(delta)
    # Fine separate flyaways catch the rim outside the wider wet locks, including the side and back views.
    outer = np.flatnonzero((y > eye[1] + 0.008 * k) & (y < top - 0.009 * k) & (abs(x) > 0.039 * k))
    lines = []
    for idx in rng.choice(outer, min(33, len(outer)), replace=False):
        pos = s.pos[idx]
        normal = s.normal[idx]
        normal = normal / max(1e-9, np.linalg.norm(normal))
        normal[1] = min(normal[1], 0.13)
        bend = np.array([np.sign(pos[0]) * 0.006 * k, -rng.uniform(0.010, 0.027) * k, 0.0008 * k])
        mid = pos + 0.49 * bend + normal * 0.004 * k
        end = pos + bend + normal * 0.0027 * k
        lines.append(([pos, mid, end], [0.86, 0.67, 0.07]))
    s.curves(
        lines,
        s.asset.finish_material("Fine wet hair filaments", (58, 59, 57), 0.54),
        "Sparse broken flyaways",
        0.00026 * k,
    )

    # A damp lock splits into individual fine fibres. Project the sweep over both scalp and
    # forehead so each wisp remains on top of the open brow when the head is turned.
    wisps = []
    skin = getattr(s.asset, "skin_bvh", None)
    for i in range(17):
        sign = 1 if i % 2 else -1
        startx = rng.uniform(0.003, 0.032) * sign * k
        endx = sign * rng.uniform(0.022, 0.066) * k
        endy = (
            eye[1]
            + rng.uniform(0.000, 0.031) * k
            + (0.012 * k if role in ("teacher", "perimeter") else 0.0)
        )
        starty = min(top - 0.007 * k, eye[1] + rng.uniform(0.070, 0.106) * k)
        for f in range(3):
            pts = []
            for t in np.linspace(0, 1, 7):
                xx = (
                    (1 - t) * startx
                    + t * endx
                    + 0.0036 * k * np.sin(4.2 * t + i)
                    + 0.0008 * k * f * np.sin(np.pi * t)
                )
                yy = (1 - t) * starty + t * endy + 0.0014 * k * (f - 1) * t
                pos = s.project(xx, yy, eye[2] + 0.02)
                if skin is not None:
                    hit = skin.ray_cast(Vector((xx, 1, yy)), Vector((0, -1, 0)), 2.0)[0]
                    if hit is not None:
                        pos[2] = min(pos[2], -hit.y)
                pos[2] -= (0.0008 + 0.0016 * np.sin(np.pi * t)) * k
                pts.append(pos)
            wisps.append((pts, [0.35, 0.75, 1.0, 0.88, 0.63, 0.31, 0.045]))
    s.curves(
        wisps,
        s.asset.finish_material("Damp brow wisps", (54, 55, 53), 0.58),
        "Swept brow strands",
        0.00029 * k,
    )


def hand_sculpt(s, rng):
    # Sculpt actual metacarpal and extensor contours. Adjacent cuts run around rather than across knuckles.
    p = s.pos
    x, y, z = p.T
    dorsal = np.clip((y + 0.002) / 0.021, 0, 1)
    delta = np.zeros_like(p)
    edge = np.exp(-(((z + 0.046) / 0.070) ** 4)) * dorsal
    for across in [-0.031, -0.013, 0.008, 0.026]:
        delta[:, 1] += 0.00140 * np.exp(-(((x - across - 0.061 * z) / 0.0056) ** 2)) * edge
    s.sculpt(delta)
    lines = []
    if s.kd is None:
        s.nearest((0.0, 0.0, 0.0))
    for across in [-0.029, -0.011, 0.008, 0.026]:
        pts = []
        for t in np.linspace(0, 1, 7):
            zz = 0.045 - 0.119 * t
            xx = across * (0.49 + 0.51 * t) + 0.003 * np.sin(2.6 * t + across * 10)
            ids = np.flatnonzero((abs(s.pos[:, 0] - xx) < 0.010) & (abs(s.pos[:, 2] - zz) < 0.012))
            if not len(ids):
                continue
            chosen = ids[np.argmax(s.pos[ids, 1])]
            pts.append(s.pos[chosen] + [0, 0.00023, 0])
        if len(pts) > 2:
            lines.append((pts, [0.10] + [0.7] * (len(pts) - 2) + [0.15]))
    s.curves(
        lines, s.asset.finish_material("Raised tendons", (135, 128, 120), 0.79), "Extensor ridges", 0.00055
    )

    def ridge(x, z, dorsal):
        ids = np.flatnonzero((abs(s.pos[:, 0] - x) < 0.0048) & (abs(s.pos[:, 2] - z) < 0.007))
        if len(ids) < 1:
            return None
        i = ids[np.argmax(s.pos[ids, 1])] if dorsal else ids[np.argmin(s.pos[ids, 1])]
        return np.array((x, s.pos[i, 1] + (0.00018 if dorsal else -0.00018), z))

    folds = []
    for x in (-0.033, -0.014, 0.006, 0.024):
        for z in (-0.085, -0.112, -0.139):
            for j in (0, 1):
                pts = [
                    ridge(x + u, z + 0.0017 * np.sin(u * 223) + j * 0.0015, True)
                    for u in np.linspace(-0.0055, 0.0055, 7)
                ]
                pts = [p for p in pts if p is not None]
                if len(pts) > 3:
                    folds.append((pts, [0.07] + [0.71] * (len(pts) - 2) + [0.07]))
    for side in (-1, 1):
        pts = [
            ridge(x, -0.072 + 0.025 * (x / 0.040) ** 2 + side * 0.008, False)
            for x in np.linspace(-0.031, 0.031, 12)
        ]
        pts = [p for p in pts if p is not None]
        if len(pts) > 3:
            folds.append((pts, [0.06] + [0.75] * (len(pts) - 2) + [0.12]))
    s.curves(
        folds,
        s.asset.finish_material("Folded knuckle skin", (101, 94, 88), 0.75),
        "Phalangeal and palmar creases",
        0.00030,
    )


def refinish(asset):
    role = asset.role
    rng = np.random.default_rng(100 + ROLES.index(role))
    wrap_index = 0
    for mesh in asset.doc["meshes"]:
        for part in list(mesh["primitives"]):
            name = asset.doc["materials"][part["material"]].get("name", "")
            mesh_name = mesh.get("name", "")
            face = mesh_name in ("Visage", "Face")
            if name == "Fractured ash skin" and face:
                action = "face"
            elif name == "Frayed linen bandage":
                action = "gauze"
            elif name == "Damp enamel":
                action = "teeth"
            elif name == "Damp hair strands":
                action = "hair"
            elif name == "Crazed knuckles":
                action = "hand"
            elif name in ("Split wool coat", "Weathered fabric"):
                action = "cloth"
            else:
                continue
            surface = Surface(asset, mesh, part, name)
            if action == "face":
                face_sculpt(surface, role, rng)
            elif action == "gauze":
                wrap(surface, wrap_index, rng)
                wrap_index += 1
            elif action == "teeth":
                enamel(surface, role, rng)
            elif action == "hair":
                groom(surface, role, rng)
            elif action == "hand":
                hand_sculpt(surface, rng)
            else:
                tailor(surface, role)
            surface.bmesh.free()


def project(asset, packed, output):
    # Preserve real meshes, rig bindings, named pivots, material nodes and packed procedural surfaces.
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(packed), merge_vertices=False, disable_bone_shape=True)
    scene = bpy.context.scene
    scene.name = "Otherworld " + asset.role
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene["reference_role"] = asset.role
    scene["sculpted_vertices"] = asset.stats["sculpted_vertices"]
    scene["authored_curve_count"] = asset.stats["curves"]
    for ob in scene.objects:
        if ob.type == "ARMATURE":
            ob.data.display_type = "STICK"
            ob.show_in_front = False
        if ob.type == "MESH":
            ob.show_wire = False
    # Exposure is opt-in. The visible imported meshes already contain the tessellated results.
    guides = bpy.data.collections.new("Editable spline guides")
    scene.collection.children.link(guides)
    mesh_objects = {ob.data.name: ob for ob in scene.objects if ob.type == "MESH"}
    for target, label, lines, radius in asset.guides:
        curve = native_curves(label, lines, radius)
        guide = bpy.data.objects.new(label, curve)
        guides.objects.link(guide)
        guide.parent = mesh_objects.get(target)
        guide["engine_primitive"] = target
    guides.hide_render = True
    guides.hide_viewport = True
    bounds = [
        ob.matrix_world @ Vector(corner)
        for ob in scene.objects
        if ob.type == "MESH"
        for corner in ob.bound_box
    ]
    span = np.asarray(bounds)
    center = Vector((span.max(0) + span.min(0)) * 0.5)
    distance = max(span.max(0) - span.min(0)) * 1.85
    direction = Vector((0.23, 1.0, 0.13) if asset.role != "hand" else (0.35, 0.6, 1.0))
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type != "VIEW_3D":
                continue
            space = area.spaces.active
            space.shading.type = "MATERIAL"
            space.overlay.show_floor = False
            space.region_3d.view_distance = distance
            space.region_3d.view_location = center
            space.region_3d.view_rotation = (-direction).to_track_quat("-Z", "Y")
    bpy.ops.file.pack_all()
    output.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(output), compress=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--projects", type=Path)
    parser.add_argument("roles", nargs="*")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :])
    for role in args.roles or ROLES:
        if role not in ROLES:
            raise ValueError(f"Unknown entity {role}")
        bpy.ops.wm.read_factory_settings(use_empty=True)
        asset = EngineGlb((args.input / (role + ".glb")).resolve())
        refinish(asset)
        out = (args.output / (role + ".glb")).resolve()
        asset.finish(out)
        if args.projects:
            project(asset, out, (args.projects / (role + ".blend")).resolve())
        print("WDFZ_BLENDER", role, json.dumps(asset.stats), flush=True)


if __name__ == "__main__":
    main()
