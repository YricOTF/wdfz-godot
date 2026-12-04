"""Round-trip the static, unskinned campus architecture between glTF and Blender.

The arrays at the API boundary use glTF's mesh-local Y-up coordinates, top-origin
UVs and linear, normalized RGB bytes. Node transforms and material definitions
stay in the original document. Blender objects carry editable, linear colors.
"""
import copy
import json
import struct
from pathlib import Path

import bpy
import numpy as np

from student_cast import GLB


_COMPONENT = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
_WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
_CORNER_KEY = np.dtype([("vertex", "<i4"), ("normal", "<f4", 3),
                        ("uv", "<f4", 2), ("color", "u1", 3)])


def read_glb(path):
    """Return the JSON document and its sole internal binary buffer."""
    data = Path(path).read_bytes()
    magic, version, length = struct.unpack_from("<4sII", data)
    if (magic, version, length) != (b"glTF", 2, len(data)):
        raise ValueError(f"{path}: invalid glTF 2 binary header")
    chunks = {}
    cursor = 12
    while cursor < length:
        size, kind = struct.unpack_from("<I4s", data, cursor)
        start = cursor + 8
        cursor = start + size
        if cursor > length:
            raise ValueError(f"{path}: truncated chunk {kind!r}")
        chunks[kind] = data[start:cursor]
    doc = json.loads(chunks[b"JSON"])
    if len(doc["buffers"]) != 1 or "uri" in doc["buffers"][0]:
        raise ValueError(f"{path}: expected a single internal buffer")
    return doc, chunks[b"BIN\0"]


def _accessor(doc, buffer, index):
    accessor = doc["accessors"][index]
    view = doc["bufferViews"][accessor["bufferView"]]
    dtype = np.dtype(_COMPONENT[accessor["componentType"]])
    width = _WIDTH[accessor["type"]]
    stride = view.get("byteStride", width * dtype.itemsize)
    offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    return np.ndarray((accessor["count"], width), dtype=dtype, buffer=buffer,
                      offset=offset, strides=(stride, dtype.itemsize))


def read_primitive(doc, buffer, prim):
    """Read positions, normals, UVs, RGB bytes and M×3 vertex indices."""
    if prim.get("mode", 4) != 4:
        raise ValueError("campus geometry requires triangle primitives")
    attrs = prim["attributes"]
    colors = _accessor(doc, buffer, attrs["COLOR_0"])[:, :3]
    if colors.dtype != np.uint8:
        maximum = np.iinfo(colors.dtype).max if colors.dtype.kind == "u" else 1.0
        colors = np.rint(np.clip(colors.astype(np.float64) / maximum, 0, 1) * 255)
    return (np.array(_accessor(doc, buffer, attrs["POSITION"]), dtype=np.float32),
            np.array(_accessor(doc, buffer, attrs["NORMAL"]), dtype=np.float32),
            np.array(_accessor(doc, buffer, attrs["TEXCOORD_0"]), dtype=np.float32),
            np.array(colors, dtype=np.uint8),
            _accessor(doc, buffer, prim["indices"]).reshape(-1, 3).copy())


def new_document(source_doc):
    """Keep scene, node and mesh indices stable; fill each mesh's primitives anew."""
    if source_doc.get("skins") or source_doc.get("animations") or any(
            "bufferView" in image for image in source_doc.get("images", ())):
        raise ValueError("binary skins, animations and embedded images need separate remapping")
    dest = GLB()
    dest.doc = copy.deepcopy(source_doc)
    dest.doc["accessors"] = []
    dest.doc["bufferViews"] = []
    dest.doc["buffers"] = [{"byteLength": 0}]
    for mesh in dest.doc["meshes"]:
        mesh["primitives"] = []
    return dest


def _axes(values, to_blender):
    # A proper rotation; winding stays unchanged.
    out = np.asarray(values, dtype=np.float32)[:, (0, 2, 1)].copy()
    out[:, 1 if to_blender else 2] *= -1
    return out


def _uv_flip(values):
    out = np.array(values, dtype=np.float32, copy=True)
    out[:, 1] = 1.0 - out[:, 1]
    return out


def make_object(name, positions, normals, uv, colors, triangles, material, collection):
    """Create an editable local-space mesh, retaining attribute seams for modifiers."""
    vertices = _axes(positions, True)
    faces = np.asarray(triangles, dtype=np.int32).reshape(-1, 3)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices.tolist(), [], faces.tolist())
    mesh.polygons.foreach_set("use_smooth", np.ones(len(mesh.polygons), dtype=np.bool_))
    mesh.update()
    mesh.normals_split_custom_set_from_vertices(_axes(normals, True).tolist())
    loops = faces.ravel()
    uv_layer = mesh.uv_layers.new(name="TEXCOORD_0")
    uv_layer.uv.foreach_set("vector", np.ascontiguousarray(_uv_flip(uv)[loops]).ravel())
    # 1 - v is not reversible in float32 near zero or a large tiled UV.
    # Keep the original scalar for corners whose Blender UV remains unchanged.
    source_v = mesh.attributes.new(name="WDFZ_gltf_v", type="FLOAT", domain="CORNER")
    source_v.data.foreach_set("value", np.ascontiguousarray(np.asarray(uv, dtype=np.float32)[loops, 1]))
    rgba = np.ones((len(vertices), 4), dtype=np.float32)
    rgba[:, :3] = np.asarray(colors, dtype=np.float32) / 255.0
    paint = mesh.color_attributes.new(name="COLOR_0", type="FLOAT_COLOR", domain="POINT")
    paint.data.foreach_set("color", rgba.ravel())
    mesh.color_attributes.active_color = paint
    if material is not None:
        mesh.materials.append(material)
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    return obj


def _append_view(dest, data, component, kind, count, **options):
    offset = len(dest.binary)
    dest.binary.extend(data.tobytes())
    dest.binary.extend(b"\0" * (-len(dest.binary) % 4))
    views, accessors = dest.doc["bufferViews"], dest.doc["accessors"]
    view = {"buffer": 0, "byteOffset": offset, "byteLength": data.nbytes}
    if "byteStride" in options:
        view["byteStride"] = options.pop("byteStride")
    accessors.append(dict(bufferView=len(views), componentType=component,
                          count=count, type=kind, **options))
    views.append(view)
    return len(accessors) - 1


def _unit_normals(positions, normals, triangles):
    """Use the adjacent triangle areas to repair missing authored normals."""
    vectors = np.array(normals, dtype=np.float64, copy=True)
    if not np.isfinite(vectors).all():
        raise ValueError("campus vertex normals contain non-finite components")
    lengths = np.linalg.norm(vectors, axis=1)
    missing = lengths <= 1e-12
    if np.any(missing):
        points = np.asarray(positions, dtype=np.float64)
        faces = triangles.reshape(-1, 3)
        cross = np.cross(points[faces[:, 1]] - points[faces[:, 0]],
                         points[faces[:, 2]] - points[faces[:, 0]])
        vectors[missing] = 0
        for corner in faces.T:
            use = missing[corner]
            np.add.at(vectors, corner[use], cross[use])
        lengths = np.linalg.norm(vectors, axis=1)
        # Opposite coincident triangles may cancel even when both are well formed.
        if np.any(lengths <= 1e-12):
            valid_faces = np.flatnonzero(np.linalg.norm(cross, axis=1) > 1e-12)
            vertices, first = np.unique(faces[valid_faces].ravel(), return_index=True)
            repair = lengths[vertices] <= 1e-12
            vectors[vertices[repair]] = cross[valid_faces[first[repair] // 3]]
            lengths = np.linalg.norm(vectors, axis=1)
            unsupported = np.flatnonzero(lengths <= 1e-12)
            if len(unsupported):
                raise ValueError(f"no usable adjacent face normal at vertex {unsupported[0]}")
    return (vectors / lengths[:, None]).astype(np.float32)


def pack_arrays(dest_glb, positions, normals, uv, colors, triangles, material_index):
    """Append one indexed glTF triangle primitive, given glTF-local arrays."""
    faces = np.asarray(triangles).reshape(-1)
    if not len(faces) or faces.min() < 0 or faces.max() >= len(positions):
        raise ValueError("triangle indices must refer to the provided positions")
    if not (len(positions) == len(normals) == len(uv) == len(colors)):
        raise ValueError("all vertex attributes must have the same vertex count")
    # Align every RGB vertex to four bytes, retaining normalized VEC3 semantics.
    rgb = np.zeros((len(colors), 4), dtype=np.uint8)
    rgb[:, :3] = colors
    unit = _unit_normals(positions, normals, faces)
    attrs = {"POSITION": dest_glb.array(positions, "VEC3", bounds=True),
             "NORMAL": dest_glb.array(unit, "VEC3"),
             "TEXCOORD_0": dest_glb.array(uv, "VEC2"),
             "COLOR_0": _append_view(dest_glb, rgb, 5121, "VEC3", len(rgb),
                                     byteStride=4, normalized=True)}
    # glTF reserves the maximum value of each component type for primitive restart.
    if faces.max() < 65535:
        indices = dest_glb.array(faces, "SCALAR", "H")
    else:
        indices = _append_view(dest_glb, np.ascontiguousarray(faces, dtype="<u4"),
                               5125, "SCALAR", len(faces))
    return {"attributes": attrs, "indices": indices, "material": int(material_index)}


def _corners(mesh):
    mesh.calc_loop_triangles()
    tri_loops = np.empty(len(mesh.loop_triangles) * 3, dtype=np.int32)
    mesh.loop_triangles.foreach_get("loops", tri_loops)
    vertices = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get("vertex_index", vertices)
    keys = np.empty(len(mesh.loops), dtype=_CORNER_KEY)
    keys["vertex"] = vertices
    n = np.empty((len(mesh.loops), 3), dtype=np.float32)
    mesh.corner_normals.foreach_get("vector", n.ravel())
    keys["normal"] = _axes(n, False)
    uv_layer = mesh.uv_layers.get("TEXCOORD_0") or mesh.uv_layers.active
    if uv_layer is None:
        keys["uv"] = 0
    else:
        uv = np.empty((len(mesh.loops), 2), dtype=np.float32)
        uv_layer.uv.foreach_get("vector", uv.ravel())
        keys["uv"] = _uv_flip(uv)
        source_v = mesh.attributes.get("WDFZ_gltf_v")
        if source_v is not None and source_v.domain == "CORNER":
            original = np.empty(len(mesh.loops), dtype=np.float32)
            source_v.data.foreach_get("value", original)
            unchanged = uv[:, 1] == 1.0 - original
            keys["uv"][unchanged, 1] = original[unchanged]
    paint = mesh.color_attributes.get("COLOR_0") or mesh.color_attributes.active_color
    if paint is None:
        keys["color"] = 255
    else:
        rgba = np.empty((len(paint.data), 4), dtype=np.float32)
        paint.data.foreach_get("color", rgba.ravel())
        paint_rgb = np.rint(np.clip(rgba[:, :3], 0, 1) * 255).astype(np.uint8)
        keys["color"] = paint_rgb[vertices] if paint.domain == "POINT" else paint_rgb
    # Deduplicate by full corner data; neither hard edges nor UV/color seams vanish.
    return np.unique(keys[tri_loops], return_inverse=True)


def pack_object(obj, dest_glb, material_index):
    """Pack the evaluated object's real triangles and corner attributes in local space."""
    deps = bpy.context.evaluated_depsgraph_get()
    evaluated = obj.evaluated_get(deps)
    mesh = evaluated.to_mesh(preserve_all_data_layers=True, depsgraph=deps)
    try:
        corners, indices = _corners(mesh)
        xyz = np.empty((len(mesh.vertices), 3), dtype=np.float32)
        mesh.vertices.foreach_get("co", xyz.ravel())
        return pack_arrays(dest_glb, _axes(xyz[corners["vertex"]], False),
                           corners["normal"], corners["uv"], corners["color"],
                           indices.reshape(-1, 3), material_index)
    finally:
        evaluated.to_mesh_clear()
