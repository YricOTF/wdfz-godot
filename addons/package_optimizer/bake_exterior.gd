extends SceneTree
## Run as a game subprocess so the exporter uses the exact non-tool campus
## builder. All products stay in the editor cache until added to the package.

const Exterior := preload("res://game/presentation/world/campus/baked_exterior.gd")


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	var directories := OS.get_cmdline_user_args()
	if directories.size() != 1:
		quit(1)
		return
	var world := CampusWorld.new()
	world.scene_id = "out"
	world.resident = true
	world.layout = CampusData.layout(world.scene_id)
	world.space = CampusSpace.new(CampusData.rooms(), world.layout, CampusData.campus())
	for tier: int in CampusData.MODEL_TIERS:
		CampusData.tier = tier
		var started := Time.get_ticks_msec()
		# Supply the tier's original geometry explicitly, even if a previous
		# package happens to be mounted in this project.
		var source := CampusData.instantiate_model(world.scene_id, tier)
		var model := world._prepare_visual(tier, source) if source != null else null
		var result := _save(model, directories[0].path_join(Exterior.PATH.get_file() % tier))
		if model != null: model.free()
		if result != OK:
			printerr("Could not bake exterior tier ", tier, ": ", error_string(result))
			world.free()
			quit(1)
			return
		print("Prepared exterior tier %d in %d ms" % [tier, Time.get_ticks_msec() - started])
	world.free()
	quit()


func _save(model: Node3D, path: String) -> Error:
	if model == null or not model.has_node(CampusShell.ROOFLINE): return ERR_INVALID_DATA
	preload("res://addons/package_optimizer/exterior_vertices.gd").compact(model)
	CampusLighting.index_exterior(model)
	var facades: Dictionary = model.get_meta("facades", {})
	if facades.is_empty(): return ERR_INVALID_DATA
	var paths := {}
	for id: String in facades:
		var facade: Node3D = facades[id]
		paths[id] = model.get_path_to(facade)
		# A flattened bridge can no longer report its GLB through scene_file_path.
		# Keep its actual input for the same source check as a raw street view.
		if id in CampusArchitecture.BRIDGE_PROXIES:
			if facade.scene_file_path != CampusArchitecture.bridge_scene(id).resource_path:
				return ERR_INVALID_DATA
			facade.set_meta(Exterior.BRIDGE_SOURCE, facade.scene_file_path)
	model.remove_meta("facades")
	model.set_meta(Exterior.FACADES, paths)
	# Flatten instance ownership so the native scene includes every runtime
	# edit (cuts, material overrides and reparented children of source scenes).
	model.scene_file_path = ""
	var instances := 0
	for child: Node in model.find_children("*", "", true, false):
		child.owner = model
		child.scene_file_path = ""
		if child is MultiMeshInstance3D:
			if not Exterior.valid_batch(child): return ERR_INVALID_DATA
			instances += child.multimesh.instance_count
	var counts := Vector2i(Exterior.static_surface_count(model), instances)
	if counts.x <= 0 or counts.y <= 0: return ERR_INVALID_DATA
	model.set_meta(Exterior.GEOMETRY, counts)
	var packed := PackedScene.new()
	var result := packed.pack(model)
	if result != OK: return result
	return ResourceSaver.save(packed, path, ResourceSaver.FLAG_COMPRESS)
