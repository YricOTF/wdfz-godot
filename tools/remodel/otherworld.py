"""Bake the reference-matched, metre-scale entities and cinematic head rigs."""

import argparse
import subprocess
from pathlib import Path
import numpy as np
from student_cast import GLB, Mesh, ROOT, posed_bones, quaternion
from student_model import StudentSources
from otherworld_hand import bake_hand
from student_motion import CLIPS, pose
from otherworld_model import Entity, HEIGHT, HEADS, primitive, gauze

DEST = ROOT / "assets/campus/figures/otherworld"


def drill_clip(glb, body_mesh):
    # Counted arm raises, elbows locked in mid-air between each count. Feet never leave their mark.
    beats = [0, 0.46, 0.63, 1.34, 1.53, 2.28, 2.52, 3.18, 3.4]
    times = glb.array(beats, "SCALAR", bounds=True)
    channels = []
    samplers = []
    for suffix, s in [("L", 1), ("R", -1)]:
        for bone, angles in [
            (
                "Arm",
                [
                    (a, 0, s * z)
                    for a, z in [
                        (5, 2),
                        (5, 2),
                        (18, 81),
                        (18, 81),
                        (148, 14),
                        (148, 14),
                        (76, 0),
                        (76, 0),
                        (5, 2),
                    ]
                ],
            ),
            ("Elbow", [(x, 0, 0) for x in [9, 9, 0, 0, 8, 8, 0, 0, 9]]),
        ]:
            channels.append(
                {
                    "sampler": len(samplers),
                    "target": {"node": body_mesh.names.index(bone + suffix) + 1, "path": "rotation"},
                }
            )
            samplers.append(
                {
                    "input": times,
                    "output": glb.array([quaternion(a) for a in angles], "VEC4"),
                    "interpolation": "LINEAR",
                }
            )
    glb.doc["animations"].append({"name": "drill_loop", "channels": channels, "samplers": samplers})


def vertex_surface(glb, mesh, material=0, jaw=False, lower=None):
    if not mesh.tris:
        return None
    points = np.asarray(mesh.vertices)
    faces = np.asarray(mesh.tris)
    a, b, c = points[faces].transpose(1, 0, 2)
    normals = np.zeros_like(points)
    area = np.cross(b - a, c - a)
    for column in faces.T:
        np.add.at(normals, column, area)
    normals /= np.maximum(1e-12, np.linalg.norm(normals, axis=1, keepdims=True))
    rgb = np.column_stack((np.clip(mesh.colors, 0, 1), np.ones(len(points))))
    attrs = {
        "POSITION": glb.array(points, "VEC3", bounds=True),
        "NORMAL": glb.array(normals, "VEC3"),
        "COLOR_0": glb.array(rgb, "VEC4"),
    }
    if jaw:
        weight = (
            np.clip((lower + 0.001 - points[:, 1]) / 0.02, 0, 1)
            if lower is not None
            else np.zeros(len(points))
        )
        indices = np.zeros((len(points), 4), int)
        indices[:, 1] = 1
        weights = np.zeros((len(points), 4))
        weights[:, 0] = 1 - weight
        weights[:, 1] = weight
        attrs["JOINTS_0"] = glb.array(indices, "VEC4", "B")
        attrs["WEIGHTS_0"] = glb.array(weights, "VEC4")
    return {"attributes": attrs, "material": material, "indices": glb.array(faces.flatten(), "SCALAR", "H")}


def accessor(glb, ix):
    a = glb.doc["accessors"][ix]
    v = glb.doc["bufferViews"][a["bufferView"]]
    dtype = {5121: "u1", 5123: "<u2", 5126: "<f4"}[a["componentType"]]
    width = {"VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
    return (
        np.frombuffer(glb.binary, dtype=dtype, count=a["count"] * width, offset=v["byteOffset"])
        .copy()
        .reshape(-1, width)
    )


def add_node(glb, name, primitives, at=None, skinned=False):
    root = glb.doc
    ix = len(root["meshes"])
    root["meshes"].append({"name": name, "primitives": primitives})
    node = {"name": name, "mesh": ix}
    if at is not None:
        node["translation"] = at.tolist()
    if skinned:
        node["skin"] = 0
    idx = len(root["nodes"])
    root["nodes"].append(node)
    root["nodes"][0]["children"].append(idx)
    return node


def seat(glb, mesh):
    shift, angles = pose("sit", 0.22)
    trans = posed_bones(mesh.bones, shift, angles)
    frames = []
    for name, (_, pos) in mesh.bones.items():
        inverse = np.eye(4)
        inverse[:3, 3] = -pos
        frames.append(trans[name] @ inverse)
    frames = np.asarray(frames)
    for prim in glb.doc["meshes"][0]["primitives"]:
        a = prim["attributes"]
        j = accessor(glb, a.pop("JOINTS_0"))
        w = accessor(glb, a.pop("WEIGHTS_0"))
        local = np.einsum("vi,vijk->vjk", w, frames[j])
        pos = accessor(glb, a["POSITION"])
        norm = accessor(glb, a["NORMAL"])
        pos = np.einsum("vij,vj->vi", local[:, :3, :3], pos) + local[:, :3, 3]
        norm = np.einsum("vij,vj->vi", local[:, :3, :3], norm)
        norm /= np.maximum(1e-12, np.linalg.norm(norm, axis=1, keepdims=True))
        a["POSITION"] = glb.array(pos, "VEC3", bounds=True)
        a["NORMAL"] = glb.array(norm, "VEC3")
    at = trans["Head"][:3, 3]
    glb.doc["nodes"] = [{"name": "SeatedPupil", "children": [1]}, {"name": "Uniform", "mesh": 0}]
    glb.doc.pop("skins")
    glb.doc.pop("animations")
    return at


def bake(role, sources, output_dir):
    e = Entity(sources, role)
    glb = GLB()
    head_only = role in HEADS
    if head_only:
        # Cinema uses the same real topology as the world cast, with a separate mandible pivot.
        jaw = e.mouth - e.pivot + np.array([0, 0.024, 0.054])
        glb.doc["nodes"] = [
            {"name": "Closeup", "children": [1, 3]},
            {"name": "head", "children": [2]},
            {"name": "jaw", "translation": jaw.tolist()},
            {"name": "Face", "mesh": 0, "skin": 0},
        ]
        inverse = np.eye(4)
        inverse[:3, 3] = -jaw
        glb.doc["skins"] = [
            {
                "name": "Skull",
                "joints": [1, 2],
                "skeleton": 1,
                "inverseBindMatrices": glb.array([np.eye(4).T.flatten(), inverse.T.flatten()], "MAT4"),
            }
        ]
        glb.doc["meshes"] = [{"name": "Face", "primitives": []}]
        glb.doc.pop("animations")
    else:
        e.tailoring()
        glb.build(e.mesh, {k: CLIPS[k] for k in ["idle", "walk"]} if role != "sit" else {})
        glb.doc["nodes"][0]["name"] = "Figure"
        if role == "person":
            drill_clip(glb, e.mesh)
        e.wardrobe(glb)
    glb.doc["materials"][0].update(name="Worn wool and hardware", doubleSided=True)
    e.flesh(glb)
    e.hair_and_eyes(glb)
    e.facial_details()
    if e.wrap:
        band = gauze(glb)
        for points, uv, faces in e.wrap:
            j = np.zeros((len(points), 4), int)
            w = j.copy().astype(float)
            w[:, 0] = 1
            primitive(glb, e.face_surfaces, points, uv, faces, j, w, band)
    mo = e.mouth[1] - e.pivot[1]
    trim = vertex_surface(glb, e.head_mesh, 0, head_only, mo)
    if trim:
        e.face_surfaces.append(trim)
    teeth_id = len(glb.doc["materials"])
    glb.doc["materials"].append(
        {"name": "Damp enamel", "pbrMetallicRoughness": {"metallicFactor": 0, "roughnessFactor": 0.33}}
    )
    if role == "roam":
        glb.doc["materials"][teeth_id]["emissiveFactor"] = [0.095, 0.066, 0.022]
    teeth = vertex_surface(glb, e.teeth, teeth_id, head_only, None)
    if teeth and role != "roam" and not head_only:
        e.face_surfaces.append(teeth)
    groom = vertex_surface(glb, e.groom_mesh, 0, head_only)
    eye_caps = [vertex_surface(glb, mesh, 0, head_only) for mesh in e.eye_trim]
    if not head_only:
        if groom:
            e.face_surfaces.append(groom)
        e.face_surfaces.extend(cap for cap in eye_caps if cap)
    if head_only:
        e.face_surfaces.remove(e.hair_surface)
        add_node(glb, "Hair", [e.hair_surface, groom], skinned=True)
        for idx, eye in enumerate(e.eyes):
            e.face_surfaces.remove(eye)
            parts = [eye, eye_caps[idx]]
            position = e.eye - e.pivot + np.array([(-1 if idx == 0 else 1) * e.eye_x, 0, 0])
            for surface in parts:
                attrs = surface["attributes"]
                coords = accessor(glb, attrs["POSITION"]) - position
                attrs["POSITION"] = glb.array(coords, "VEC3", bounds=True)
                attrs.pop("JOINTS_0", None)
                attrs.pop("WEIGHTS_0", None)
            add_node(glb, "EyeL" if idx == 0 else "EyeR", parts, position)
        if teeth:
            add_node(glb, "Mouth", [teeth], skinned=True)
        glb.doc["meshes"][0]["primitives"] = e.face_surfaces
        add_node(glb, "Bodice", e.bodice(glb))
    else:
        for surf in e.face_surfaces:
            for key in ["JOINTS_0", "WEIGHTS_0"]:
                surf["attributes"].pop(key, None)
        at = seat(glb, e.mesh) if role == "sit" else e.pivot
        head_node = add_node(glb, "Visage", e.face_surfaces, at)
        if role in ("person", "sit", "teacher", "roam"):
            face = glb.doc["meshes"][head_node["mesh"]]
            face["extras"] = {"targetNames": ["Jaw"]}
            face["weights"] = [0.0]
            for surf in e.face_surfaces:
                pts = accessor(glb, surf["attributes"]["POSITION"])
                jaw = np.clip((mo + 0.003 - pts[:, 1]) / 0.026, 0, 1) * np.clip(
                    (-0.025 - pts[:, 2]) / 0.042, 0, 1
                )
                delta = np.zeros_like(pts)
                delta[:, 1] = -0.024 * jaw
                delta[:, 2] = 0.005 * jaw
                surf["targets"] = [{"POSITION": glb.array(delta, "VEC3", bounds=True)}]
        if role == "roam":
            grin_idx = len(glb.doc["nodes"])
            head_node["children"] = [grin_idx]
            glb.doc["nodes"].append({"name": "LuminousGrin", "children": [grin_idx + 1]})
            tooth_idx = len(glb.doc["meshes"])
            glb.doc["meshes"].append({"name": "Enamel", "primitives": [teeth]})
            glb.doc["nodes"].append({"name": "Enamel", "mesh": tooth_idx})
    glb.doc["asset"]["generator"] = "WDFZ otherworld reference cast"
    glb.doc["nodes"][0]["extras"] = {
        "standing_height_m": HEIGHT[role],
        "eye_midpoint": (e.eye - e.pivot).tolist(),
        "eye_half_spacing": e.eye_x,
        "lip_midpoint": (e.mouth - e.pivot).tolist(),
        "anatomy_scale": e.factor,
    }
    if e.lip_shape:
        glb.doc["nodes"][0]["extras"]["lip_profile"] = e.lip_shape
    glb.save(output_dir / (role + ".glb"))
    print(f"{role}: {HEIGHT[role]:.2f} m, {len(glb.binary)/1e6:.2f} MB", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", type=Path, default=ROOT / "build/student-art/hm08.obj")
    parser.add_argument("roles", nargs="*")
    parser.add_argument("--base-output", type=Path, default=ROOT / "build/otherworld-base")
    parser.add_argument("--blend-dir", type=Path, default=None)
    parser.add_argument(
        "--base-only",
        action="store_true",
        help="write the intermediate binding inputs for the Blender pass",
    )
    args = parser.parse_args()
    cache = args.base.parent
    source = StudentSources(args.base, cache, cache / "system-assets.zip")
    DEST.mkdir(exist_ok=True, parents=True)
    args.base_output.mkdir(parents=True, exist_ok=True)
    roles = args.roles or [*HEIGHT, "hand"]
    for role in roles:
        if role == "hand":
            bake_hand(source, args.base_output)
        else:
            bake(role, source, args.base_output)
    if not args.base_only:
        command = [
            "blender",
            "--background",
            "--factory-startup",
            "--threads",
            "2",
            "--python-exit-code",
            "1",
            "--python",
            str(Path(__file__).with_name("otherworld_blender.py")),
            "--",
            "--input",
            str(args.base_output),
            "--output",
            str(DEST),
        ]
        if args.blend_dir:
            command.extend(["--projects", str(args.blend_dir)])
        subprocess.run([*command, *roles], check=True)
