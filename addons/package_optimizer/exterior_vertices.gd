extends RefCounted
## Export only. Fold byte-identical vertices after every cut and material change.
## Restrict this to the generated static V2 layout with 16-bit triangle indices.
## A format, LOD or stride change must preserve the original surface.
const FORMAT := RenderingServer.ARRAY_FLAG_FORMAT_VERSION_2 | Mesh.ARRAY_FORMAT_VERTEX \
	| Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_COLOR \
	| Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_INDEX


static func compact(model: Node3D) -> void:
	var copies := {}
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh as ArrayMesh
		if mesh == null: continue
		if not copies.has(mesh): copies[mesh] = _compact_mesh(mesh)
		if copies[mesh] != mesh: node.mesh = copies[mesh]


static func _compact_mesh(mesh: ArrayMesh) -> ArrayMesh:
	if mesh.resource_local_to_scene or mesh.get_script() != null or mesh.shadow_mesh != null or mesh.get_blend_shape_count() != 0:
		return mesh
	var surfaces: Array = mesh.get("_surfaces")
	if surfaces.size() != mesh.get_surface_count(): return mesh
	var saved := 0
	for surface: Dictionary in surfaces:
		saved += compact_surface(surface)
	if saved == 0: return mesh
	var copy := ArrayMesh.new()
	copy.set("_surfaces", surfaces)
	if copy.get("_surfaces") != surfaces: return mesh
	copy.resource_name = mesh.resource_name
	copy.custom_aabb = mesh.custom_aabb
	copy.lightmap_size_hint = mesh.lightmap_size_hint
	copy.blend_shape_mode = mesh.blend_shape_mode
	for key: StringName in mesh.get_meta_list(): copy.set_meta(key, mesh.get_meta(key))
	return copy


static func compact_surface(surface: Dictionary) -> int:
	if surface.get("format") != FORMAT or surface.get("primitive") != Mesh.PRIMITIVE_TRIANGLES or surface.has("lods"):
		return 0
	var count := int(surface.get("vertex_count", 0))
	if count < 3 or count >= 65536: return 0
	var index_count := int(surface.get("index_count", 0))
	var vertices: PackedByteArray = surface.get("vertex_data", PackedByteArray())
	var attributes: PackedByteArray = surface.get("attribute_data", PackedByteArray())
	var indices: PackedByteArray = surface.get("index_data", PackedByteArray())
	if index_count <= 0 or index_count % 3 != 0 or indices.size() != index_count * 2: return 0
	var pos := RenderingServer.mesh_surface_get_format_vertex_stride(FORMAT, count)
	var frame := RenderingServer.mesh_surface_get_format_normal_tangent_stride(FORMAT, count)
	var attr := RenderingServer.mesh_surface_get_format_attribute_stride(FORMAT, count)
	if pos != 12 or frame != 8 or attr != 12: return 0
	if vertices.size() != count * (pos + frame) or attributes.size() != count * attr: return 0
	var ids := {}
	var remap := PackedInt32Array()
	var positions := PackedByteArray()
	var frames := PackedByteArray()
	var colors_uv := PackedByteArray()
	for i in count:
		var offset := count * pos + i * frame
		var point := vertices.slice(i * pos, (i + 1) * pos)
		var basis := vertices.slice(offset, offset + frame)
		var extra := attributes.slice(i * attr, (i + 1) * attr)
		var key := point + basis + extra
		if not ids.has(key):
			ids[key] = ids.size()
			positions.append_array(point)
			frames.append_array(basis)
			colors_uv.append_array(extra)
		remap.append(ids[key])
	if ids.size() == count: return 0
	var rewritten := PackedByteArray()
	rewritten.resize(indices.size())
	for k in range(0, indices.size(), 2):
		var original := indices.decode_u16(k)
		if original >= count: return 0
		rewritten.encode_u16(k, remap[original])
	surface.vertex_count = ids.size()
	surface.vertex_data = positions + frames
	surface.attribute_data = colors_uv
	surface.index_data = rewritten
	return count - ids.size()
