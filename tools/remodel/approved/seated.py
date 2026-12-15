"""Bake the actual two sit_loop clips to one textured, immutable surface per pupil."""
import argparse
import sys
from io import BytesIO
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial.transform import Rotation

from glbio import Glb

sys.path.append(str(Path(__file__).resolve().parents[1]))
from student_cast import GLB
from student_model import image_material


def skin_at_rest(actor):
    """Compose the first key of the held sitting clip, including translated hips."""
    doc = actor.doc
    nodes = [dict(n) for n in doc["nodes"]]
    clip = next(a for a in doc["animations"] if a["name"] == "sit_loop")
    for channel in clip["channels"]:
        track = clip["samplers"][channel["sampler"]]
        target = channel["target"]
        nodes[target["node"]][target["path"]] = actor.accessor(track["output"])[0]
    world = {}

    def visit(i, parent):
        node = nodes[i]
        local = np.eye(4)
        local[:3, :3] = Rotation.from_quat(node.get("rotation", [0, 0, 0, 1])).as_matrix()
        local[:3, :3] *= node.get("scale", [1, 1, 1])
        local[:3, 3] = node.get("translation", [0, 0, 0])
        world[i] = parent @ local
        for child in node.get("children", []):
            visit(child, world[i])

    for root in doc["scenes"][doc.get("scene", 0)]["nodes"]:
        visit(root, np.eye(4))
    skin = doc["skins"][0]
    inv_bind = actor.accessor(skin["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
    return (np.stack([world[i] for i in skin["joints"]]) @ inv_bind)[:, :3]


def compact(p):
    import meshoptimizer
    # Collapse triangles in bind space, preserving the UV islands and vertex normals.
    idx = p["indices"].astype(np.uint32).ravel()
    kind = p["material"]
    fraction = .22 if "casualsuit" in kind else .26
    if kind == "Skin":
        fraction = .48
    if kind == "R05_Braid":
        fraction = .50
    if kind == "high-poly":
        fraction = .55
    if kind == "teeth_base" or "Fringe" in kind or "Slider" in kind:
        fraction = .12
    dst = np.empty_like(idx)
    count = meshoptimizer.simplify(
        dst, idx, np.ascontiguousarray(p["POSITION"]),
        target_index_count=max(12, int(fraction*len(idx))//3*3), target_error=.02)
    if count == 0:
        return np.unique(idx, return_inverse=True)
    return np.unique(dst[:count], return_inverse=True)


def make_seat(out, path, name):
    actor = Glb(path)
    rig = skin_at_rest(actor)
    doc = actor.doc
    paint = Image.new("RGB", (2048, 1024), "white")
    cells = [(0, 0, 1024), (1024, 0, 824), (1024, 824, 192), (1216, 824, 192),
             (1408, 824, 192), (1600, 824, 192), (1848, 0, 192), (1848, 192, 192),
             (1848, 384, 192), (1848, 576, 192), (1848, 768, 192)]
    sheets = {}
    streams = {key: [] for key in ("POSITION", "NORMAL", "TEXCOORD_0", "COLOR_0")}
    offset = 0
    indices = []
    for p in actor.primitives():
        # The row shares one opaque draw per pupil. Do not flatten alpha
        # wisps to opaque needles. The main cap and braid stay skinned.
        if p["material"] == "R05_Flyaways":
            continue
        use, triangles = compact(p)
        mat = next(m for m in doc["materials"] if m["name"] == p["material"])
        base = mat["pbrMetallicRoughness"]
        vertex = p["POSITION"][use]
        transforms = np.einsum("ni,nijk->njk", p["WEIGHTS_0"][use], rig[p["JOINTS_0"][use]])
        posed = np.einsum("nij,nj->ni", transforms[:, :, :3], vertex) + transforms[:, :, 3]
        normal = np.einsum("nij,nj->ni", transforms[:, :, :3], p["NORMAL"][use])
        normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
        uv = np.tile([.998, .998], (len(use), 1))
        if "baseColorTexture" in base:
            image = doc["textures"][base["baseColorTexture"]["index"]]["source"]
            if image not in sheets:
                x, y, width = cells[len(sheets)]
                size = width-8
                src = Image.open(BytesIO(actor.image_bytes(image))).convert("RGB")
                tile = src.resize((size, size), Image.Resampling.LANCZOS)
                paint.paste(Image.fromarray(np.pad(np.asarray(tile), ((4, 4), (4, 4), (0, 0)), "edge")), (x, y))
                sheets[image] = (x+4, y+4, size)
            x, y, size = sheets[image]
            uv = ([x, y] + p["TEXCOORD_0"][use].clip(0, 1)*size)/np.array(paint.size)
        color = np.tile(base.get("baseColorFactor", [1., 1., 1., 1.]), (len(use), 1))
        if "COLOR_0" in p:
            color[:, :3] *= p["COLOR_0"][use, :3]
        streams["POSITION"].append(posed)
        streams["NORMAL"].append(normal)
        streams["TEXCOORD_0"].append(uv)
        streams["COLOR_0"].append(np.round(color.clip(0, 1)*255))
        indices.append(triangles.ravel()+offset)
        offset += len(use)
    if offset >= 65536:
        raise ValueError("A seated mesh must fit one uint16 index buffer")
    bounds = np.vstack(streams["POSITION"])
    print(name, offset, sum(map(len, indices))//3, bounds.min(0).round(4), bounds.max(0).round(4))
    attrs = {}
    for key, arrays in streams.items():
        values = np.vstack(arrays)
        color = key == "COLOR_0"
        attrs[key] = out.array(values, f"VEC{values.shape[1]}", "B" if color else "f",
                               bounds=key == "POSITION", normalized=color)
    prim = {"attributes": attrs, "indices": out.array(np.concatenate(indices), "SCALAR", "H"),
            "material": image_material(out, name+"Twill", paint, .87)}
    material = out.doc["materials"][prim["material"]]
    material["extras"] = {"wdfz_specular_factor": .29}
    index = len(out.doc["meshes"])
    out.doc["nodes"].append({"name": name, "mesh": index})
    out.doc["scenes"][0]["nodes"].append(index)
    out.doc["meshes"].append({"name": name, "primitives": [prim]})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("boy", type=Path)
    parser.add_argument("girl", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    classroom = GLB()
    classroom.doc["scenes"][0]["nodes"].clear()
    classroom.doc["materials"].clear()
    del classroom.doc["animations"], classroom.doc["skins"]
    make_seat(classroom, args.boy, "SeatedBoy")
    make_seat(classroom, args.girl, "SeatedGirl")
    classroom.save(args.out)


if __name__ == "__main__":
    main()
