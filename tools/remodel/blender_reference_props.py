"""Rebuild the real Godot object, garage and event meshes with Blender 4.3.

blender -b -t 4 --factory-startup --python-exit-code 1 -P tools/remodel/blender_reference_props.py -- all
Append --blend-dir /your/workshop to save editable Blender files, stock surface previews and measurements.
"""

import argparse
from array import array
import json
import os
from pathlib import Path
import re
from math import cos
from collections import defaultdict
import struct
import sys
import tempfile

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from reference_prop_details import detailed_objects, detailed_vehicle, fixtures

ROOT = HERE.parents[1]
DEST = ROOT / "assets/campus/props"
LIB = ROOT / "assets/campus/finishes"
PACKAGES = {
    "objects": ("school_objects", detailed_objects),
    "vehicle": ("garage_vehicle", detailed_vehicle),
    "fixtures": ("school_fixtures", fixtures),
}


def finish(code, table):
    if code in table:
        return table[code]
    mat = bpy.data.materials.new("Finish_" + code)
    mat.use_nodes = True
    if (LIB / (code + ".tres")).is_file():
        txt = (LIB / (code + ".tres")).read_text()
        match = re.search(r"^roughness = ([\d.]+)", txt, re.M)
        mat.roughness = float(match[1]) if match else 0.66
        match = re.search(r"^metallic = ([\d.]+)", txt, re.M)
        mat.metallic = float(match[1]) if match else 0.0
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (1, 1, 1, 1)
    shader.inputs["Roughness"].default_value = mat.roughness
    shader.inputs["Metallic"].default_value = mat.metallic
    table[code] = mat
    return mat


def xyz(local):
    return (float(local[0]), float(-local[2]), float(local[1]))


def workshop_mesh(name, model, materials, parent):
    positions = []
    faces = []
    ids = []
    use = []
    normal = []
    texcoord = array("f")
    rgba = array("f")
    for code, part in model.parts.items():
        seen = {}
        poly_keys = set()
        use.append(finish(code, materials))
        for first, n in part.polygons:
            cp = []
            indices = []
            for c in range(first, first + n):
                co = xyz(part.vertices[c])
                key = tuple(round(x, 7) for x in co)
                index = seen.get(key)
                if index is None:
                    index = len(positions)
                    seen[key] = index
                    positions.append(co)
                if index not in indices:
                    indices.append(index)
                    cp.append(c)
            key = tuple(sorted(indices))
            if len(indices) < 3 or key in poly_keys:
                continue
            poly_keys.add(key)
            faces.append(indices)
            ids.append(len(use) - 1)
            for c in cp:
                normal.append(xyz(part.normals[c]))
                u, v = part.uv[c]
                texcoord.extend((u, 1 - v))
                color = part.colors[c]
                rgba.extend((color[0] / 255.0, color[1] / 255.0, color[2] / 255.0, 1.0))
    mesh = bpy.data.meshes.new(name + "__formed")
    mesh.from_pydata(positions, [], faces, shade_flat=False)
    mesh.update()
    for mat in use:
        mesh.materials.append(mat)
    mesh.polygons.foreach_set("material_index", ids)
    uv_layer = mesh.uv_layers.new(name="UVMap")
    uv_layer.data.foreach_set("uv", texcoord)
    colour = mesh.color_attributes.new(name="FinishTint", type="BYTE_COLOR", domain="CORNER")
    colour.data.foreach_set("color", rgba)
    mesh.color_attributes.active_color = colour
    mesh.normals_split_custom_set(normal)
    mesh.validate(clean_customdata=False)
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(ob)
    ob.parent = parent
    # Connected sharp edges receive a real bevel. UVs, linear tints and authored smooth normals
    # stay on the loops; the evaluated mesh, including the modifier, is what Godot receives.
    widths = {
        "sedan": 0.006,
        "sedan_low": 0.003,
        "dashboard": 0.0024,
        "driver_rim": 0.0018,
        "mirror_frame": 0.0015,
        "cabinet_latch": 0.00042,
        "medkit": 0.00065,
    }
    flat = {
        "anniversary_cloth",
        "rain_ripple",
        "concrete_fracture",
        "clock_cover",
        "mirror_glass",
        "reagent_meniscus",
        "paper",
        "sedan_low",
        "coil",
        "watch",
        "compass",
        "can",
        "bottle",
        "vial",
        "torch",
        "goggles",
        "driver_rim",
    }
    if name not in flat:
        width = widths.get(name, 0.00026)
        edge_faces = defaultdict(list)
        for face in mesh.polygons:
            for k in face.edge_keys:
                edge_faces[k].append(face)
        weights = mesh.attributes.new("bevel_weight_edge", "FLOAT", "EDGE")
        min_length = width * (10 if name in ("sedan", "dashboard") else 12)
        for edge in mesh.edges:
            a, b = edge.vertices
            if (mesh.vertices[a].co - mesh.vertices[b].co).length < min_length:
                continue
            sides = edge_faces.get(edge.key, ())
            if len(sides) == 2 and all(f.area > width * width * 22 for f in sides):
                angle = sides[0].normal.dot(sides[1].normal)
                if -0.93 < angle < cos(0.73):
                    weights.data[edge.index].value = 1
        bevel = ob.modifiers.new("Manufactured edge radius", "BEVEL")
        bevel.width = width
        bevel.segments = 2
        bevel.limit_method = "WEIGHT"
        bevel.harden_normals = True
    # MikkTSpace tangents need triangles/quads, including the die-cut edges of concave keys.
    tessellate = ob.modifiers.new("Tangent-space triangulation", "TRIANGULATE")
    tessellate.min_vertices = 4
    tessellate.keep_custom_normals = True
    return ob


def edit_project(path, materials, objects):
    # Finishes in the editable workshop are the authored procedural swatches shipped by the game.
    # The runtime swaps glTF material slots by code, so its package has no duplicated bitmap payload.
    for code, mat in materials.items():
        tree = mat.node_tree
        nodes = tree.nodes
        links = tree.links
        shader = nodes.get("Principled BSDF")
        source = (LIB / (code + ".tres")).read_text()

        def mapped(image_file, loc, linear=False):
            if not image_file.exists():
                return None
            texture = nodes.new("ShaderNodeTexImage")
            texture.image = bpy.data.images.load(str(image_file), check_existing=True)
            if linear:
                texture.image.colorspace_settings.name = "Non-Color"
            texture.image.pack()
            texture.location = loc
            return texture

        base = LIB / "maps" / code
        high = base.with_name(code + "_detail.png")
        texture = mapped(high if high.exists() else base.with_suffix(".png"), (-760, 270))
        tint = nodes.new("ShaderNodeVertexColor")
        tint.layer_name = "FinishTint"
        tint.location = (-760, 30)
        mix = nodes.new("ShaderNodeMixRGB")
        mix.blend_type = "MULTIPLY"
        mix.inputs[0].default_value = 1
        mix.location = (-430, 240)
        links.new(texture.outputs["Color"], mix.inputs[1])
        links.new(tint.outputs["Color"], mix.inputs[2])
        links.new(mix.outputs[0], shader.inputs["Base Color"])
        normal = mapped(base.with_name(code + "_normal.png"), (-760, -370), True)
        if normal:
            normal_map = nodes.new("ShaderNodeNormalMap")
            normal_map.location = (-390, -230)
            links.new(normal.outputs["Color"], normal_map.inputs["Color"])
            links.new(normal_map.outputs[0], shader.inputs["Normal"])
        orm = mapped(base.with_name(code + "_orm.png"), (-760, -695), True)
        if orm:
            channels = nodes.new("ShaderNodeSeparateColor")
            channels.mode = "RGB"
            channels.location = (-405, -620)
            links.new(orm.outputs["Color"], channels.inputs[0])
            links.new(channels.outputs["Green"], shader.inputs["Roughness"])
            if mat.metallic > 0:
                links.new(channels.outputs["Blue"], shader.inputs["Metallic"])
        alpha = re.search(r"^albedo_color = Color\([^)]*, ([\d.]+)\)", source, re.M)
        if alpha and float(alpha[1]) < 1:
            a = float(alpha[1])
            shader.inputs["Alpha"].default_value = a
            mat.diffuse_color = (1, 1, 1, a)
        if code == "N01":
            shader.inputs["Coat Weight"].default_value = 0.62
            shader.inputs["Coat Roughness"].default_value = 0.23
    package = path.stem
    polished = None
    if "K06" in materials and package in ("school_objects", "garage_vehicle"):
        polished = materials["K06"].copy()
        polished.name = "Finish_K06 · polished reflector"
        shader = polished.node_tree.nodes.get("Principled BSDF")
        for inp, val in [("Roughness", 0.20), ("Metallic", 0.43), ("Specular IOR Level", 0.82)]:
            socket = shader.inputs[inp]
            for link in list(socket.links):
                polished.node_tree.links.remove(link)
            socket.default_value = val
    for code, alpha in [("N09", 0.21), ("K02", 0.17)]:
        if code in materials:
            mat = materials[code]
            mat.node_tree.nodes.get("Principled BSDF").inputs["Alpha"].default_value = alpha
            mat.diffuse_color = (1, 1, 1, alpha)
    for i, ob in enumerate(objects):
        if polished and ob.name in ("torch", "sedan", "sedan_low"):
            for slot in ob.material_slots:
                if slot.material == materials["K06"]:
                    slot.material = polished
        if package == "school_objects":
            ob.location = (i % 8 * 0.55, i // 8 * 0.56, 0)
        if package == "garage_vehicle":
            ob.location = [(0, 0, 0), (0, 3.3, 0), (0, 5, 0), (1.5, 5, 0)][i]
        if package == "school_fixtures":
            ob.location = (i % 3 * 2.0, i // 3 * 2.0, 0) if ob.name != "anniversary_cloth" else (0, 8.5, 0)
    viewpoints = {
        "school_objects": ((1.85, 1.36, 0), 3.15),
        "garage_vehicle": ((0, 2.0, 0.49), 7.1),
        "school_fixtures": ((0, 4.0, 0), 11.0),
    }
    location, distance = viewpoints[package]
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                space = area.spaces.active
                space.shading.type = "MATERIAL"
                space.overlay.show_extras = False
                space.region_3d.view_location = location
                space.region_3d.view_distance = distance
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(path), compress=True)


def gltf_doc(path):
    with path.open("rb") as src:
        header = src.read(20)
        n = struct.unpack_from("<I", header, 12)[0]
        return json.loads(src.read(n))


def build(kind, blend_dir):
    package, maker = PACKAGES[kind]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    root = bpy.data.objects.new(package, None)
    bpy.context.collection.objects.link(root)
    materials = {}
    objects = [workshop_mesh(name, model, materials, root) for name, model in maker().items()]
    # Keep partial writes out of Godot's filesystem scanner.
    with tempfile.TemporaryDirectory() as temporary:
        path = Path(temporary) / (package + ".glb")
        bpy.ops.export_scene.gltf(
            filepath=str(path),
            export_format="GLB",
            export_animations=False,
            export_apply=True,
            export_vertex_color="ACTIVE",
            export_texcoords=True,
            export_normals=True,
            export_tangents=True,
            export_yup=True,
            export_materials="EXPORT",
            export_image_format="NONE",
            export_unused_images=False,
            export_extras=False,
        )
        doc = gltf_doc(path)
        accessors = doc["accessors"]
        assert {n["name"] for n in doc["nodes"] if "mesh" in n} == {o.name for o in objects}
        assert all(mat["name"].startswith("Finish_") for mat in doc["materials"])
        counts = {}
        for data in doc["meshes"]:
            for prim in data["primitives"]:
                assert {"POSITION", "NORMAL", "TANGENT", "TEXCOORD_0", "COLOR_0"} <= set(prim["attributes"]), (
                    data["name"]
                )
            counts[data["name"]] = sum(accessors[prim["indices"]]["count"] // 3 for prim in data["primitives"])
        destination = DEST / path.name
        # /tmp can be mounted separately in standalone workshops, so replace a sibling atomically.
        staging = destination.with_suffix(".building")
        staging.write_bytes(path.read_bytes())
        os.replace(staging, destination)
    result = {
        "asset": package,
        "generator": doc["asset"]["generator"],
        "blender": bpy.app.version_string,
        "nodes": len(objects),
        "triangles": counts,
        "bytes": destination.stat().st_size,
        "materials": [x["name"] for x in doc["materials"]],
    }
    if blend_dir:
        blend_dir.mkdir(parents=True, exist_ok=True)
        edit_project(blend_dir / (package + ".blend"), materials, objects)
        (blend_dir / (package + ".json")).write_text(json.dumps(result, indent=2) + "\n")
    print("WDFZ workshop:", package, len(objects), "meshes", sum(counts.values()), "triangles")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("group", choices=["all", *PACKAGES], default="all", nargs="?")
    parser.add_argument("--blend-dir", type=Path)
    opts = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else [])
    for group in PACKAGES if opts.group == "all" else [opts.group]:
        build(group, opts.blend_dir)
