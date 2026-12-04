"""Fit lifted bark plates to the actual trunks of the detailed campus trees.

blender -b --python-exit-code 1 -P tools/remodel/blender_tree_bark.py -- /path/to/Bark.blend
"""
from pathlib import Path
import base64
import hashlib
import json
import math
import random
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
from blender_campus_io import read_glb, read_primitive

TO_BLENDER = Matrix.Rotation(math.pi / 2, 4, "X")
PROFILE = [(-.34, -.50), (.24, -.43), (.47, -.07), (.36, .31), (.10, .45), (-.17, .43), (-.45, .18)]


class Trunk:
    def __init__(self, positions, triangles):
        verts = positions[:, [0, 2, 1]].copy()
        verts[:, 1] *= -1
        faces = verts[triangles]
        # Ignore the crown and branches far from the lower trunk.
        faces = faces[(faces[:, :, 2].min(1) < 2.4) & (faces[:, :, 2].max(1) > .10)
                      & (np.linalg.norm(faces[:, :, :2], axis=2).min(1) < .65)]
        self.faces = faces
        indices = np.arange(faces.shape[0] * 3).reshape(-1, 3)
        self.bvh = BVHTree.FromPolygons(faces.reshape(-1, 3).tolist(), indices.tolist(), all_triangles=True)

    def center(self, height):
        points = []
        for polygon in self.faces:
            for first, last in zip(polygon, np.roll(polygon, -1, axis=0)):
                if (first[2] > height) == (last[2] > height):
                    continue
                factor = (height - first[2]) / (last[2] - first[2])
                xy = first[:2] + (last[:2] - first[:2]) * factor
                if np.linalg.norm(xy) < .6:
                    points.append(xy)
        if not points:
            return None
        lo, hi = np.percentile(points, (7, 93), axis=0)
        return Vector((*(.5 * (lo + hi)), height))

    def surface(self, angle, height):
        center = self.center(height)
        if center is None:
            return None
        direction = Vector((math.cos(angle), math.sin(angle), 0.0))
        hit, normal, _, radius = self.bvh.ray_cast(center, direction, .60)
        if hit is None or not .07 <= radius <= .5:
            return None
        if normal.dot(direction) < 0:
            normal.negate()
        return hit, normal, radius


    def fits(self, points, triangles):
        # A fork can give adjacent angular samples on separate branches. Reject
        # that patch rather than spanning air or cutting back through the trunk.
        for i, j, k in triangles:
            a, b, c = points[i], points[j], points[k]
            for p in ((a+b+c)/3, (a+b)*.5, (b+c)*.5, (c+a)*.5):
                hit, normal, _, distance = self.bvh.find_nearest(p)
                if distance > .0135 or (p-hit).dot(normal) < -.002:
                    return False
        return True

def make_plates(name, trunk, seed, material):
    rng = random.Random(seed)
    vertices, faces, colors = [], [], []
    used = set()
    for trial in range(60):
        if len(faces) + 11 > 200:
            break
        row, sector = divmod(trial % 20, 5)
        if (row, sector) in used:
            continue
        angle = math.tau * ((sector + .45 * (row % 2) + rng.uniform(-.17, .17)) / 5)
        height = .48 + row * .41 + rng.uniform(-.09, .09)
        centre = trunk.surface(angle, height)
        if centre is None:
            continue
        width = rng.uniform(.070, .139)
        length = rng.uniform(.19, .34)
        curl = rng.uniform(.006, .012)
        lean = rng.uniform(-.30, .30)
        cap = []
        for (u, v), lift in zip(PROFILE, (.03, .04, .04, .55, 1., .58, .03)):
            raised = height + (v + rng.uniform(-.055, .055)) * length
            theta = angle + ((u + rng.uniform(-.080, .080)) * width + lean * (raised-height)) / centre[2]
            hit = trunk.surface(theta, raised)
            if hit is None:
                break
            point, normal, _ = hit
            cap.append(point + normal * (.00055 + curl * lift))
        if len(cap) != len(PROFILE):
            continue
        start = len(vertices)
        # The underside returns to the measured tree surface along the lifted lip.
        # The broken upper edge folds back onto the curved trunk rather
        # than leaving a hollow, knife-like silhouette at a grazing angle.
        root_hit = trunk.surface(angle + lean * .17 * length / centre[2], height + .17 * length)
        if root_hit is None:
            continue
        underlip = root_hit[0] + root_hit[1] * .0004
        patch = cap + [centre[0] + centre[1] * (.002 + curl*.40), underlip]
        surface = [(i, (i+1)%7, 7) for i in range(7)]
        surface += [(i+1, i, 8) for i in range(2,6)]
        if not trunk.fits(patch, surface):
            continue
        used.add((row, sector))
        vertices.extend(patch)
        tone = rng.uniform(.93, 1.)
        shades = [tone * v for v in (.98, .99, 1., .97, .98, .97, .99, 1.)] + [.37]
        colors.extend([(v, v * .985, v * .95, 1.0) for v in shades])
        faces.extend(tuple(start+i for i in face) for face in surface)
    if not faces:
        raise ValueError(f"{name} has no plates touching the trunk")
    assert len(faces) <= 200
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    for face in mesh.polygons:
        face.use_smooth = face.index % 11 < 7
    mesh.materials.append(material)
    paint = mesh.color_attributes.new(name="Bark tone", type="FLOAT_COLOR", domain="POINT")
    paint.data.foreach_set("color", np.array(colors, dtype=np.float32).ravel())
    mesh.color_attributes.active_color = paint
    # Blender and Godot both have a valid tangent basis. Godot projects the
    # shared bark finish in world space to keep the plates in phase with the trunk.
    uv = mesh.uv_layers.new(name="Bark UV")
    for loop in mesh.loops:
        x, y, z = vertices[loop.vertex_index]
        uv.data[loop.index].uv = (math.atan2(y, x) / math.tau + .5, z)
    return mesh


def main():
    output = Path(sys.argv[sys.argv.index("--")+1]).resolve()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    material = bpy.data.materials.new("WDFZ_SLOT_E02_flake")
    material.use_nodes = True
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (.123, .114, .083, 1.)
    shader.inputs["Roughness"].default_value = .95
    slots = json.loads((ROOT/"assets/campus/layout/instance_finishes.json").read_text())
    roles = slots["slots"][slots["scenes"]["3/out"]]
    doc, binary = read_glb(ROOT/"assets/campus_q3/scenes/out.glb")
    meshes, guides = {}, {}
    placements = []
    instance_count = 0
    for node in doc["nodes"]:
        if roles.get(node["name"]) != "E02":
            continue
        primitive = doc["meshes"][node["mesh"]]["primitives"][0]
        xyz, _, _, _, tris = read_primitive(doc, binary, primitive)
        key = hashlib.sha256(xyz.tobytes() + tris.tobytes()).digest()
        if key not in meshes:
            fitted = Trunk(xyz, tris)
            meshes[key] = make_plates("Bark fit %02d" % (len(meshes)+1), fitted,
                                      int.from_bytes(key[:4], "little"), material)
            guides[key] = fitted.faces
        transforms = np.frombuffer(base64.b64decode(node["extras"]["wdfz_instances"]), dtype="<f4").reshape(-1, 12)
        for row in transforms:
            obj = bpy.data.objects.new("Bark " + node["name"], meshes[key])
            bpy.context.collection.objects.link(obj)
            matrix = np.eye(4)
            matrix[:3, :3] = row[:9].reshape(3, 3).T
            matrix[:3, 3] = row[9:]
            obj.matrix_world = TO_BLENDER @ Matrix(matrix.tolist()) @ TO_BLENDER.inverted()
            obj.select_set(True)
            placements.append((key, obj))
            instance_count += 1
    output.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    glb = ROOT/"assets/campus/architecture/tree_bark.glb"
    bpy.ops.export_scene.gltf(filepath=str(glb), export_format="GLB", use_selection=True,
                              export_normals=True, export_tangents=True, export_animations=False,
                              export_materials="EXPORT", export_vertex_color="ACTIVE")
    # Fit guides are only in the working file. Opening it starts at the exact
    # specimen used for the in-game night and daylight inspection.
    collection = bpy.data.collections.new("Trunk fitting guides")
    bpy.context.scene.collection.children.link(collection)
    guide_meshes = {}
    focus = None
    for key, obj in placements:
        if key not in guide_meshes:
            points, index = np.unique(guides[key].reshape(-1,3), axis=0, return_inverse=True)
            guide = bpy.data.meshes.new("Host surface " + obj.name)
            guide.from_pydata(points.tolist(), [], index.reshape(-1,3).tolist())
            guide.update()
            guide_meshes[key] = guide
        host = bpy.data.objects.new("Fit guide " + obj.name, guide_meshes[key])
        collection.objects.link(host)
        host.matrix_world = obj.matrix_world.copy()
        host.display_type = "WIRE"
        host.hide_render = True
        host.hide_select = True
        obj.select_set(False)
        if obj.name == "Bark inst98": focus = obj
    if focus:
        focus.select_set(True)
        bpy.context.view_layer.objects.active = focus
        target = TO_BLENDER @ Vector((68.06, 1.16, 190.02))
        eye = TO_BLENDER @ Vector((68.64, 1.32, 190.45))
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type == "VIEW_3D":
                    view = area.spaces.active.region_3d
                    view.view_location = target
                    view.view_distance = 1.1
                    view.view_rotation = (target-eye).to_track_quat("-Z", "Y")
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.ops.wm.save_as_mainfile(filepath=str(output))
    print("Bark projections:", instance_count, "trees,", len(meshes), "trunk meshes, triangles:",
          [len(m.polygons) for m in meshes.values()])


if __name__ == "__main__":
    main()
