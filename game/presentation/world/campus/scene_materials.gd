class_name SceneMaterials
extends RefCounted
## Resolve geometry-authored physical materials without discarding printed faces,
## vertex palettes on mixed legacy props, or the live lighting channels.
const SLOTS := preload("res://game/presentation/world/campus/campus_surface_slots.gd")
const FINISHES := preload("res://game/presentation/world/reference_finishes.gd")
static var _variants: Dictionary[String, WeakRef] = {}
static var _variants_lock := Mutex.new()
const MATTE := 0.9


static func has_vertex_palette(mesh: ArrayMesh, surface: int) -> bool:
	return mesh != null and (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0


## Both the old world builder and the new metric models supply object-local UVs.
## The source UV period varies by family. Keep the mapping fixed to a moving
## door, chair, or lift instead of projecting textures in stationary world space.
static func _reference(old: BaseMaterial3D, quality: int) -> BaseMaterial3D:
	var id: String = old.get_meta(SLOTS.SLOT, "")
	var name := old.resource_name
	if name.begins_with("WDFZ_SLOT_"): id = name.trim_prefix("WDFZ_SLOT_")
	if name.begins_with("WDFZ_REF_"):
		# A separately authored interactive prop can have its own UV scale, tint
		# and stateful emission. Its renderer controls those variants directly.
		if not old.has_meta(SLOTS.PERIOD): return old
		id = String(old.get_meta("reference_id", ""))
	if name.begins_with("wdfz_live:"): id = SLOTS.LIVE.get(name, "")
	if id == "": return null
	var modeled_blade := id.ends_with("_blade") or bool(old.get_meta(&"campus_modeled_leaf", false))
	id = id.trim_suffix("_blade")
	var bark_flake := id.ends_with("_flake") or bool(old.get_meta(&"campus_bark_flake", false))
	id = id.trim_suffix("_flake")
	var detail := FINISHES.detail_level(quality)
	if old.get_meta(&"campus_material_detail", -1) == detail: return old
	var reference := FINISHES.material(id, quality)
	if reference == null: return null
	var period := float(old.get_meta(SLOTS.PERIOD, 1.0))
	if name.begins_with("wdfz_live:"):
		# Lighting collects these exact names and continually writes albedo_color.
		# Keep its instance identity and response when quality changes in a live room.
		old.albedo_texture = reference.albedo_texture
		old.normal_enabled = reference.normal_enabled
		old.normal_texture = reference.normal_texture
		old.normal_scale = reference.normal_scale
		old.roughness = reference.roughness
		old.roughness_texture = reference.roughness_texture
		old.roughness_texture_channel = reference.roughness_texture_channel
		old.metallic = reference.metallic
		old.metallic_texture = reference.metallic_texture
		old.metallic_texture_channel = reference.metallic_texture_channel
		old.ao_enabled = reference.ao_enabled
		old.ao_texture = reference.ao_texture
		old.ao_texture_channel = reference.ao_texture_channel
		old.texture_filter = reference.texture_filter
		# Multiply the authored glass by the lamp state, so switching the
		# practical off also extinguishes its HDR contribution.
		old.emission_enabled = detail == 2 and (reference.emission_enabled or id == "L02")
		if old.emission_enabled:
			old.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			old.emission_texture = reference.albedo_texture
			old.set_meta(&"campus_lamp_emission", reference.emission_energy_multiplier if reference.emission_enabled else .36)
		else:
			old.emission_texture = null
		old.set_meta(&"campus_material_detail", detail)
		return old
	var key := "%s/%s/%s/%s/%s" % [id,detail,period,modeled_blade,bark_flake]
	_variants_lock.lock()
	var weak := _variants.get(key) as WeakRef
	var cached := weak.get_ref() as BaseMaterial3D if weak != null else null
	_variants_lock.unlock()
	if cached != null: return cached
	# A streaming worker can wait for the main thread to allocate rendering resources.
	var material := reference.duplicate() as BaseMaterial3D
	material.resource_name = reference.resource_name
	material.uv1_scale = Vector3.ONE * (period / float(reference.get_meta("reference_span_m",1.0)))
	if id == "E02" and (bark_flake or is_equal_approx(period, SLOTS.METRES.bark)):
		# Legacy trunks stretched one UV vertically across a whole tree. Keep
		# bark fissures at a physical scale on these stationary campus trees.
		if detail == 2:
			material.uv1_triplanar = true
			material.uv1_world_triplanar = true
			material.uv1_triplanar_sharpness = 5.0
			material.uv1_scale = Vector3.ONE / float(reference.get_meta("reference_span_m"))
		else:
			material.uv1_scale *= Vector3(1.6, 4.2, 1.0)
	if bark_flake:
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = false
		material.set_meta(&"campus_bark_flake", true)
	if modeled_blade:
		material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.set_meta(&"campus_modeled_leaf",true)
	material.set_meta(SLOTS.PERIOD, period)
	material.set_meta(&"campus_material_detail", detail)
	_variants_lock.lock()
	weak = _variants.get(key) as WeakRef
	cached = weak.get_ref() as BaseMaterial3D if weak != null else null
	if cached == null: _variants[key] = weakref(material)
	_variants_lock.unlock()
	return cached if cached != null else material


## Imported resources are shared with streaming previews. All tiers use the same
## response, and repeat applications never rewrite a live material.
static func apply(model: Node, quality: int) -> int:
	if model == null:
		return 0
	var meshes := {}
	for n: Node in model.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).mesh != null:
			meshes[(n as MeshInstance3D).mesh] = true
	for n: Node in model.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := (n as MultiMeshInstance3D).multimesh
		if mm != null and mm.mesh != null:
			meshes[mm.mesh] = true
	# A glTF material may be shared by surfaces with and without COLOR_0.
	# Include the authored colour whenever any surface supplies it. This also
	# repairs imports where the colours survived but their material flag did not.
	var palettes: Dictionary[BaseMaterial3D, bool] = {}
	var changed := 0
	for mesh: Mesh in meshes:
		var array_mesh := mesh as ArrayMesh
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i) as BaseMaterial3D
			if mat == null: continue
			var finish := _reference(mat, quality)
			if finish:
				if finish != mat:
					mesh.surface_set_material(i, finish)
					changed += 1
				continue
			if not palettes.get(mat, false):
				palettes[mat] = mat.vertex_color_use_as_albedo or has_vertex_palette(array_mesh, i)
	for mat: BaseMaterial3D in palettes:
		var restore_color := palettes[mat] and not mat.vertex_color_use_as_albedo
		var matte := mat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED and (
			mat.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT or mat.specular_mode != BaseMaterial3D.SPECULAR_DISABLED
			or not is_zero_approx(mat.metallic) or not is_equal_approx(mat.roughness, MATTE))
		if restore_color: mat.vertex_color_use_as_albedo = true
		if matte:
			mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
			mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			mat.metallic = 0.0
			mat.roughness = MATTE
		if restore_color or matte: changed += 1
	return changed
