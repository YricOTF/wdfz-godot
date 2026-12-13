@tool
extends EditorScenePostImport
## Share byte-identical embedded textures within one imported model. Materials
## stay independent and the source GLB remains usable by the Android fallback.

func _post_import(scene: Node) -> Object:
	# A clean import with this switch restores the original per-slot resources.
	if OS.get_environment("WDFZ_KEEP_EMBEDDED_TEXTURES") == "1": return scene
	var pool := {}
	var seen := {}
	if scene is MeshInstance3D: _visit(scene, pool, seen)
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		_visit(node, pool, seen)
	return scene


static func _visit(node: MeshInstance3D, pool: Dictionary, seen: Dictionary) -> void:
	if node.mesh == null or not node.mesh.is_built_in(): return
	for index in node.mesh.get_surface_count():
		var mat := node.mesh.surface_get_material(index) as BaseMaterial3D
		if mat == null or not mat.is_built_in() or seen.has(mat): continue
		seen[mat] = true
		for slot in BaseMaterial3D.TEXTURE_MAX:
			var tex := mat.get_texture(slot) as PortableCompressedTexture2D
			if tex == null: continue
			var shared := _intern(tex, slot, pool)
			if shared != tex: mat.set_texture(slot, shared)


static func _intern(tex: PortableCompressedTexture2D, slot: int, pool: Dictionary) -> PortableCompressedTexture2D:
	if tex.resource_local_to_scene or not tex.is_built_in() or tex.get_script() != null: return tex
	if not tex.resource_name.is_empty() or not tex.get_meta_list().is_empty(): return tex
	var data: PackedByteArray = tex.get("_data")
	if data.is_empty(): return tex
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	# glTF packs AO, roughness and metallic into separate channels. Their
	# selectors belong to the material. Keep linear maps away from color maps.
	if slot in [BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_ROUGHNESS]:
		slot = BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION
	elif slot == BaseMaterial3D.TEXTURE_EMISSION:
		slot = BaseMaterial3D.TEXTURE_ALBEDO
	var key := str(slot) + "/" + hash.finish().hex_encode()
	var first := pool.get(key) as PortableCompressedTexture2D
	if first == null:
		pool[key] = tex
	elif (first.size_override == tex.size_override and first.keep_compressed_buffer == tex.keep_compressed_buffer
			and first.get("_data") == data):
		return first
	return tex
