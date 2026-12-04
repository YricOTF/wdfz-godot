"""Bind the X08 continuous hand surface to the five independent cinematic finger controls."""

import numpy as np
from PIL import Image
from student_cast import GLB
from otherworld_materials import damage, material
from student_model import textured_primitive


def bake_hand(sources, directory):
    base = sources.base
    body = sources.shapes["female-young"]
    origin = base.joint("r-hand", body)

    def mark(finger, joint):
        return base.joint(f"r-finger-{finger}-{joint}", body)

    def unit(v):
        return v / np.linalg.norm(v)

    axis_z = -unit(mark(3, 1) - origin)
    across = mark(2, 1) - mark(5, 1)
    axis_x = unit(across - axis_z * (across @ axis_z))
    axis_y = np.cross(axis_z, axis_x)
    transform = np.stack((axis_x, axis_y, axis_z)) * 0.095 / np.linalg.norm(mark(3, 1) - origin)
    world = (body - origin) @ transform.T
    # The dorsal nail plane should face +Y; keep each anatomical digit in the correct lateral order.
    names = ["WristRoot", "Palm"]
    parents = [None, 0]
    positions = [np.array([0.0, 0.0, 0.14]), np.zeros(3)]
    for finger in range(1, 6):
        for joint in range(1, 4):
            names.append(f"Digit{finger}_{joint}")
            parents.append(1 if joint == 1 else len(names) - 2)
            positions.append(transform @ (mark(finger, joint) - origin))
    # Four phalanges can fold in the abnormal preset. In the ordinary hand the extra
    # hinge rests at identity and the surface follows the natural three-bone chain.
    ghost_bones = []
    for finger in range(2, 6):
        middle = 3 + (finger - 1) * 3
        distal = middle + 1
        extra = len(names)
        ghost_bones.append((middle, distal, extra))
        names.append(f"Digit{finger}_Fold")
        parents.append(middle)
        parents[distal] = extra
        positions.append((positions[middle] + positions[distal]) * 0.5)
    influence = np.zeros((len(body), len(names)))
    for name, rows in sources.weights.items():
        if not name.endswith(".R"):
            continue
        j = 1 if "wrist" in name or "hand" in name or "metacarpal" in name else 0
        if name.startswith("finger"):
            digits = name.split(".")[0].replace("finger", "").split("-")
            j = 2 + (int(digits[0]) - 1) * 3 + int(digits[1]) - 1
        weights = np.asarray(rows)
        influence[weights[:, 0].astype(int), j] += weights[:, 1]
    for middle, distal, extra in ghost_bones:
        bone = positions[distal] - positions[middle]
        progress = (world - positions[middle]) @ bone / (bone @ bone)
        share = influence[:, middle] * np.clip((progress - 0.26) / 0.44, 0, 1)
        influence[:, middle] -= share
        influence[:, extra] = share
    joints = np.argsort(-influence, axis=1)[:, :4]
    weights = np.take_along_axis(influence, joints, axis=1)
    weights /= np.maximum(1e-8, weights.sum(axis=1, keepdims=True))
    faces = []
    for poly in base.groups["body"]:
        ids = [v for v, _ in poly]
        x, y, z = world[ids].mean(0)
        if -0.225 < z < 0.145 and abs(x) < 0.113 and abs(y) < 0.076:
            faces.append(poly)
    glb = GLB()
    glb.doc["nodes"] = [{"name": "AnatomicalHand", "children": [1, len(names) + 1]}]
    glb.doc["meshes"] = [{"name": "HandSurface", "primitives": []}]
    glb.doc.pop("animations")
    for i, (name, rest, parent) in enumerate(zip(names, positions, parents)):
        node = {
            "name": name,
            "translation": (rest - (positions[parent] if parent is not None else 0)).tolist(),
        }
        children = [j + 1 for j, par in enumerate(parents) if par == i]
        if children:
            node["children"] = children
        glb.doc["nodes"].append(node)
    glb.doc["nodes"].append({"name": "HandSurface", "mesh": 0, "skin": 0})
    inv = []
    for pos in positions:
        mat = np.eye(4)
        mat[:3, 3] = -pos
        inv.append(mat.T.flatten())
    glb.doc["skins"] = [
        {
            "name": "HandRig",
            "skeleton": 1,
            "joints": list(range(1, len(names) + 1)),
            "inverseBindMatrices": glb.array(inv, "MAT4"),
        }
    ]
    size = 768
    src = next(
        n
        for n in sources.pack.namelist()
        if n.startswith("skins/young_asian_female/") and n.endswith(".png")
    )
    lum = np.asarray(sources.image(src, size).convert("L").resize((size, size)), float)
    crack, ridge, small, cloud, gr = damage(size, 23)
    soot = np.clip((cloud - 0.51) * 2.0, 0, 1)
    c = (
        np.array([124, 118, 110])
        + ((lum - 150) * 0.56 + (cloud - 0.5) * 23 + (small - 0.5) * 12 - 48 * crack + 9 * ridge + gr)[
            :, :, None
        ]
    )
    mat = material(
        glb,
        "Crazed knuckles",
        c,
        -0.60 * crack + 0.22 * ridge + gr * 0.05,
        0.80 - 0.23 * soot - 0.13 * crack,
        0.74,
    )
    textured_primitive(glb, world, base.uv, faces, joints, weights, mat)
    # Tiny convex nail plates and chipped distal edges follow the terminal phalanx.
    glb.doc["materials"].append(
        {
            "name": "Tarnished nails",
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.29, 0.266, 0.222, 1.0],
                "metallicFactor": 0,
                "roughnessFactor": 0.49,
            },
        }
    )
    for finger in range(1, 6):
        a = positions[2 + (finger - 1) * 3 + 2]
        b = transform @ (mark(finger, 4) - origin)
        t = unit(b - a)
        right = unit(np.cross([0, 1, 0], t))
        up = unit(np.cross(t, right))
        r = 0.005 if finger < 5 else 0.00375
        cen = b - t * 0.009 + up * 0.0055
        pts = [
            cen + right * (r * np.sin(u)) + t * (0.0075 * np.cos(u))
            for u in np.linspace(0, 2 * np.pi, 16, endpoint=False)
        ]
        pts.append(cen + up * 0.0013)
        arr = np.asarray(pts)
        uv = np.zeros((17, 2))
        polys = [[(16, 16), (i, i), ((i + 1) % 16, (i + 1) % 16)] for i in range(16)]
        ji = np.zeros((17, 4), int)
        wi = np.zeros((17, 4))
        ji[:, 0] = 2 + (finger - 1) * 3 + 2
        wi[:, 0] = 1
        textured_primitive(glb, arr, uv, polys, ji, wi, len(glb.doc["materials"]) - 1)
    # The torn sleeve is a cuff around the actual forearm, with an irregular rolled edge and
    # a lining. Wrists and fingertips remain completely independent of the sleeve's binding.
    v = []
    uv = []
    rings = []
    rng = np.random.default_rng(13)
    N = 38
    fringe = rng.uniform(-0.010, 0.008, N + 1)
    for k, (z, pad) in enumerate(
        ((0.050, 0.003), (0.051, 0.007), (0.059, 0.008), (0.100, 0.007), (0.148, 0.008))
    ):
        src = world[
            (abs(world[:, 2] - z) < 0.018) & (abs(world[:, 0]) < 0.073) & (abs(world[:, 1]) < 0.060)
        ]
        for j, a in enumerate(np.linspace(0, 2 * np.pi, N + 1)):
            dr = np.array([np.cos(a), np.sin(a)])
            r = (src[:, :2] @ dr).max() + pad + 0.0017 * np.cos(7 * a)
            v.append([*(dr * r), z + (fringe[j] if k < 2 else 0.16 * fringe[j] if k == 2 else 0)])
            uv.append([j / N, k / 4])
        rings.append(list(range(len(v) - N - 1, len(v))))
    polys = []
    for lo, hi in zip(rings, rings[1:]):
        for j in range(N):
            polys.append([(i, i) for i in (lo[j], lo[j + 1], hi[j + 1], hi[j])])
    n = 256
    yy, xx = np.mgrid[:n, :n]
    _, _, small, cloud, gr = damage(n, 41)
    weave = 0.8 * np.sin(xx * 2.12 + yy * 0.23) + np.sin(yy * 1.96)
    textile = material(
        glb,
        "Torn sleeve",
        np.array([66, 67, 63]) + ((cloud - 0.5) * 19 + (small - 0.5) * 9 + 2 * weave + gr)[:, :, None],
        0.11 * weave + 0.045 * gr,
        0.94 - 0.10 * cloud,
        0.67,
    )
    glb.doc["materials"][textile]["doubleSided"] = True
    ji = np.zeros((len(v), 4), int)
    wi = np.zeros((len(v), 4))
    wi[:, 0] = 1
    textured_primitive(glb, np.asarray(v), np.asarray(uv), polys, ji, wi, textile)
    glb.save(directory / "hand.glb")
