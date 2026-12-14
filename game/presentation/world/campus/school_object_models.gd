class_name SchoolObjectModels
extends RefCounted
## Authored meshes have one indexed surface per finish. Keep the small catalogue shared
## across drops; moving or highlighting an item never changes another item's materials.
const OBJECTS := "res://assets/campus/props/school_objects.glb"
const FIXTURES := "res://assets/campus/props/school_fixtures.glb"
const VEHICLE := "res://assets/campus/props/garage_vehicle.glb"
static var _catalogues := {}
static var _mesh_variants: Dictionary[String, WeakRef] = {}
static var _catalogue_lock := Mutex.new()
static var _material_lock := Mutex.new()
static var _finishes: Dictionary[String, WeakRef] = {}


static var _catalogue_epoch := 0


## Mounted cars and handheld objects retain their own mesh references.
## Release the old dictionary outside the mutex: disposal can call the renderer.
static func release_catalogues() -> void:
	_catalogue_lock.lock()
	var retired := _catalogues
	_catalogues = {}
	_mesh_variants.clear()
	_catalogue_epoch += 1
	_catalogue_lock.unlock()
	retired.clear()


static func _catalogue(path: String) -> Dictionary:
	var key := CampusData.actor_key(path)
	_catalogue_lock.lock()
	var epoch := _catalogue_epoch
	var cached: Variant = _catalogues.get(key)
	_catalogue_lock.unlock()
	if cached != null: return cached
	# RenderingServer may need the main thread while a streaming worker loads or
	# duplicates a mesh. Only hold the cache lock while reading or publishing it.
	var meshes := {}
	var packed := CampusData.actor_scene(path)
	if packed:
		var scene := packed.instantiate()
		for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			meshes[String(part.name)] = part.mesh
		scene.free()
	_catalogue_lock.lock()
	cached = _catalogues.get(key)
	if cached == null and epoch == _catalogue_epoch: _catalogues[key] = meshes
	_catalogue_lock.unlock()
	return cached if cached != null else meshes


static func finish(id: String, quality: int, vertex_tints := false, polished := false) -> StandardMaterial3D:
	var stock := ReferenceFinishes.material(id, quality)
	if not vertex_tints or not stock: return stock
	var key := "%s/%d/%d" % [id, ReferenceFinishes.detail_level(quality), int(polished)]
	_material_lock.lock()
	var entry := _finishes.get(key) as WeakRef
	var cached := entry.get_ref() as StandardMaterial3D if entry != null else null
	_material_lock.unlock()
	if cached != null: return cached
	var material := stock.duplicate() as StandardMaterial3D
	material.resource_name = stock.resource_name
	material.vertex_color_use_as_albedo = true
	if id in ["O05","P05","M09"]:
		# The thin strokes and chalk stick already have their own silhouette.
		material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	match id:
		"N01":
			material.clearcoat_enabled = true
			material.clearcoat = .62
			material.clearcoat_roughness = .23
		"N02":
			material.metallic_specular = .22
		"N04":
			material.albedo_color = Color("#777f78")
	if polished:
		# Stamped optical cups and bare wheel lips share the zinc stock with our cast latches,
		# but their faces have a smoother machined finish.
		material.roughness_texture = null
		material.metallic_texture = null
		material.metallic = .43
		material.roughness = .20
		material.metallic_specular = .82
	if id in ["N09", "K02"]:
		# A thin cover exposes the actual reflectors, lamps and pressed ridges beneath.
		material.albedo_color.a = .21 if id == "N09" else .17
	if not material.emission_enabled:
		material.emission_enabled = true
		material.emission_texture = material.albedo_texture
		material.emission_energy_multiplier = .085
		material.emission = Color.BLACK
	# Colours of these meshes are linear glTF vertex colours.
	material.vertex_color_is_srgb = false
	_material_lock.lock()
	entry = _finishes.get(key) as WeakRef
	cached = entry.get_ref() as StandardMaterial3D if entry != null else null
	if cached == null: _finishes[key] = weakref(material)
	_material_lock.unlock()
	return cached if cached != null else material


static func raw_mesh(id: String, path: String = OBJECTS) -> Mesh:
	return _catalogue(path).get(id) as Mesh


static func make(id: String, path: String = OBJECTS, quality: int = -1) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.name = id
	var tier := CampusData.tier if quality < 0 else quality
	item.mesh = _finished_mesh(id, path, tier)
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return item


static func _finished_mesh(id: String, path: String, tier: int) -> ArrayMesh:
	var stock := raw_mesh(id, path) as ArrayMesh
	if stock == null: return null
	var key := "%s/%s/%d" % [stock.get_instance_id(), id, ReferenceFinishes.detail_level(tier)]
	_catalogue_lock.lock()
	var entry := _mesh_variants.get(key) as WeakRef
	var cached := entry.get_ref() as ArrayMesh if entry != null else null
	_catalogue_lock.unlock()
	if cached != null: return cached
	# The mesh owns its finishes even when a drop and pickup arrive in the same frame.
	var mesh := stock.duplicate() as ArrayMesh
	for surface in mesh.get_surface_count():
		var source := mesh.surface_get_material(surface)
		if source and source.resource_name.begins_with("Finish_"):
			var id_finish := source.resource_name.trim_prefix("Finish_")
			var machined := id_finish == "K06" and id in ["torch", "sedan", "sedan_low"]
			mesh.surface_set_material(surface, finish(id_finish, tier, true, machined))
	_catalogue_lock.lock()
	entry = _mesh_variants.get(key) as WeakRef
	cached = entry.get_ref() as ArrayMesh if entry != null else null
	if cached == null: _mesh_variants[key] = weakref(mesh)
	_catalogue_lock.unlock()
	return cached if cached != null else mesh


## Legacy garage exports split each sedan into different surface batches per tier.
## The original car origins coincide with the vehicle tiles. Wheel stops and number
## plates have their own offsets and remain where the level designer put them.
static func refit_garage(model: Node3D, room: Dictionary, quality: int) -> void:
	var centres: Array[Vector2] = []
	var grid: Array = room.get("grid", [])
	for row in grid.size():
		for col in String(grid[row]).length():
			if String(grid[row])[col] == "V":
				centres.append(CampusGeometry.to_scene(room, CampusGeometry.tile_center(room, col, row)))
	var original: Array[MultiMeshInstance3D] = []
	var frames: Dictionary[Vector3, Transform3D] = {}
	for batch: MultiMeshInstance3D in model.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := batch.multimesh
		if mm == null or mm.mesh == null or mm.instance_count == 0: continue
		# Body, upholstery, lights, trim and mirrors were all instanced in car-local metres.
		var bounds := mm.mesh.get_aabb()
		if bounds.end.y > 1.58 or bounds.position.y < -.03 or bounds.end.x > 2.03 or bounds.position.x < -2.03: continue
		var batch_frames: Array[Transform3D] = []
		for i in mm.instance_count:
			var xf := CampusPreview.instance_transform(batch, i)
			var origin := xf.origin
			var nearest := Vector2(origin.x, origin.z)
			if absf(origin.y) > .05 or not centres.any(func(centre: Vector2) -> bool: return centre.distance_squared_to(nearest) < .45 * .45):
				break
			batch_frames.append(xf)
		if batch_frames.size() != mm.instance_count: continue
		original.append(batch)
		for xf in batch_frames:
			frames[xf.origin] = xf
	if frames.is_empty(): return
	var mesh := _finished_mesh("sedan_low" if quality < 2 else "sedan", VEHICLE, quality)
	if mesh == null: return
	var batch := MultiMeshInstance3D.new()
	batch.name = "ParkedCars"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = frames.size()
	var poses := PackedFloat32Array()
	for xf: Transform3D in frames.values():
		for col: Vector3 in [xf.basis.x,xf.basis.y,xf.basis.z,xf.origin]:
			poses.append(col.x)
			poses.append(col.y)
			poses.append(col.z)
	CampusPreview.upload_instances(mm, poses, PackedFloat32Array())
	batch.set_meta("campus_transforms", poses)
	batch.multimesh = mm
	model.add_child(batch)
	for old in original: old.free()
