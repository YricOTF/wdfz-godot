class_name ReferenceFinishes
extends RefCounted
## One shared finish per projection and detail level. Geometry in the lowest
## tiers only loads the colour map. Streamed rooms own the actual resources.

const DIRECTORY := "res://assets/campus/finishes/"
static var _variants: Dictionary[String, WeakRef] = {}
static var _cache_lock := Mutex.new()


static func material(id: String, quality: int = 2) -> StandardMaterial3D:
	return _get_finish(id, detail_level(quality), false)


static func world_material(id: String, quality: int = 2) -> StandardMaterial3D:
	return _get_finish(id, detail_level(quality), true)


static func detail_level(quality: int) -> int:
	if quality < 2: return 0
	return 2 if quality >= 3 and RenderingServer.get_current_rendering_method() == "forward_plus" else 1


static func _get_finish(id: String, detail: int, world_projection: bool) -> StandardMaterial3D:
	var key := "%s/%d/%d" % [id, detail, int(world_projection)]
	_cache_lock.lock()
	var entry := _variants.get(key) as WeakRef
	var existing := entry.get_ref() as StandardMaterial3D if entry != null else null
	_cache_lock.unlock()
	if existing: return existing
	var path := DIRECTORY + id + ".tres"
	if not ResourceLoader.exists(path): return null
	var base := load(path) as StandardMaterial3D
	if not base: return null
	var use_normal := detail > 0 and float(base.get_meta(&"reference_relief_mm", 0)) > 0.0
	var use_orm := detail > 0 and base.has_meta(&"reference_orm")
	var near_color := detail > 0 and base.has_meta(&"reference_near_color")
	var result := base
	if world_projection or use_normal or use_orm or near_color or detail == 2:
		result = base.duplicate()
		result.resource_name = base.resource_name
	if detail == 2:
		result.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if near_color:
		result.albedo_texture = load(DIRECTORY + "maps/" + id + "_detail.png")
	if world_projection:
		result.uv1_triplanar = true
		result.uv1_world_triplanar = true
		result.uv1_triplanar_sharpness = 5.0
		result.uv1_scale = Vector3.ONE / float(base.get_meta(&"reference_span_m"))
	if use_normal:
		result.normal_texture = load(DIRECTORY + "maps/" + id + "_normal.png")
		result.normal_enabled = result.normal_texture != null
	if use_orm:
		var orm := load(DIRECTORY + "maps/" + id + "_orm.png") as Texture2D
		if orm:
			result.ao_enabled = true
			result.ao_texture = orm
			result.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			result.roughness_texture = orm
			result.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			result.roughness = 1
			if base.metallic > 0.0:
				result.metallic_texture = orm
				result.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
				result.metallic = 1
	# Builds for adjoining storeys can overlap. Load outside the lock and use
	# the same live material if the other streaming thread populated it first.
	_cache_lock.lock()
	entry = _variants.get(key) as WeakRef
	existing = entry.get_ref() as StandardMaterial3D if entry != null else null
	if not existing: _variants[key] = weakref(result)
	_cache_lock.unlock()
	return existing if existing else result
