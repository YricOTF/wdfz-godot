extends SceneTree
## B2 room comparison. Use the same --room ID on bake, capture and comparison.

var _folder := "res://build/mesh-share-classroom/"
var _scratch := ""
const NativeRange := preload("res://tools/benchmarks/native_scene_range.gd")
const MATERIALS := &"proof_mesh_materials"
const SHARED_TIERS := [1, 2]
const CORRIDOR_MESH := &"teach1_m4"
const RSCC := preload("res://addons/package_optimizer/rscc.gd")
const CAMERAS := {
	"teach1": [[8, 7, 10, 10, "classroom"], [17, 17, 24, 17, "corridor"]],
	"admin1": [[8, 8, 5, 15, "office"], [15, 18, 29, 18, "corridor"]],
	"lab2": [[8, 8, 5, 14, "lab"], [12, 17, 25, 17, "corridor"]],
	"dorm1": [[4, 3, 5, 6, "room"], [7, 8, 22, 8, "corridor"]],
	"garage1": [[48, 12, 23, 12, "ramp"], [33, 18, 40, 9, "aisle"]],
}
var _room := "teach1"
var failures := 0
var _space: CampusSpace


func _initialize() -> void:
	call_deferred("_run")


func _expect(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr(reason)


func _signature(mesh: Mesh) -> String:
	_expect(ResourceSaver.save(mesh, _scratch) == OK, "Could not serialize mesh")
	return FileAccess.get_sha256(_scratch)


func _geometry(mesh: Mesh) -> Mesh:
	var shape := mesh.duplicate() as Mesh
	for surface in shape.get_surface_count(): shape.surface_set_material(surface, null)
	return shape


func _save(resource: Resource, path: String) -> int:
	if ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS) != OK:
		_expect(false, "Could not save " + path)
		return 0
	var result := RSCC.compact(FileAccess.get_file_as_bytes(path))
	if result.has("error"):
		_expect(false, "Could not verify " + path + ": " + String(result.error))
		return 0
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(result.data)
	file.close()
	return result.data.size()


func _save_scene(model: Node3D, path: String) -> int:
	var scene := PackedScene.new()
	_expect(scene.pack(model) == OK, "Could not repack floor scene")
	return _save(scene, path)


func _snapshot(model: Node3D) -> Dictionary:
	var result := {}
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null: continue
		var mesh: Mesh = node.mesh
		var materials := []
		for slot in mesh.get_surface_count():
			var material := mesh.surface_get_material(slot)
			if material == null:
				materials.append(null)
				continue
			var props := {}
			for item: Dictionary in material.get_property_list():
				if int(item.usage) & PROPERTY_USAGE_STORAGE == 0 or String(item.name).begins_with("resource_"): continue
				var value: Variant = material.get(item.name)
				props[item.name] = value.resource_path if value is Resource else value
			materials.append([material.get_class(), props])
		result[String(model.get_path_to(node))] = [node.transform, _signature(_geometry(mesh)), materials]
	return result


func _hydrate(model: Node3D) -> void:
	var restored := {}
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if not node.has_meta(MATERIALS): continue
		# Runtime callers inspect the material on the mesh during campus batching.
		# Restore that API before passing the node to any of those callers.
		var source: Array = node.get_meta(MATERIALS)
		var mesh_id: int = source[0]
		if not restored.has(mesh_id):
			var mesh := node.mesh.duplicate() as Mesh
			var materials: Array = source[1]
			for slot in materials.size(): mesh.surface_set_material(slot, materials[slot])
			restored[mesh_id] = mesh
		node.mesh = restored[mesh_id]
		node.remove_meta(MATERIALS)


func _inspect_campus(model: Node3D, tier: int, render: bool) -> Dictionary:
	var view := SubViewport.new()
	view.size = Vector2i(768, 432)
	view.own_world_3d = true
	root.add_child(view)
	var room := CampusWorld.new()
	room.scene_id = _room
	room.space = _space
	room.resident = true
	room.streamed_detail = true
	room.prepare_collision()
	room._install_model(room._prepare_visual(tier, model), tier)
	view.add_child(room)
	await physics_frame
	await physics_frame

	var doors := room._door_leaves.keys()
	doors.sort()
	var samples := []
	var floors := 0
	for row: Array in CAMERAS[_room]:
		var point := CampusGeometry.to_scene(room.layout, CampusGeometry.tile_center(room.layout, row[0], row[1]))
		var other := CampusGeometry.to_scene(room.layout, CampusGeometry.tile_center(room.layout, row[2], row[3]))
		var eye := Vector3(point.x, 1.55, point.y)
		var target := Vector3(other.x, 1.4, other.y)
		var state := room.get_world_3d().direct_space_state
		var floor := state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye - Vector3.UP * 2.0, 1))
		var sight := state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, target, 1))
		floors += int(not floor.is_empty())
		samples.append([floor.get("position"), floor.get("normal"), sight.get("position"), sight.get("normal")])
	_expect(floors > 0, "Campus rays did not hit any floor")
	var result := {"doors": {}, "samples": samples, "frames": []}
	if not render:
		for key: String in doors:
			room.set_door_open(key, true)
		await physics_frame
		for key: String in doors:
			var leaves: Dictionary = room._door_leaves[key]
			var closed: Node3D = leaves.get("closed")
			var opened: Node3D = leaves.get("open")
			var body: CollisionShape3D = room._door_bodies.get(key)
			result.doors[key] = [
				null if closed == null else [closed.transform, closed.visible],
				null if opened == null else [opened.transform, opened.visible],
				null if body == null else [body.transform, body.disabled],
			]
		if _room == "garage1":
			_expect(doors.is_empty(), "Unexpected hinged door in the garage")
		else:
			_expect(not doors.is_empty(), "Campus fixture did not bind any doors")
		view.queue_free()
		return result

	var camera := Camera3D.new()
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color("353336")
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("bbb6ad")
	camera.environment.ambient_light_energy = 0.8
	view.add_child(camera)
	camera.make_current()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for row: Array in CAMERAS[_room]:
		var a := CampusGeometry.to_scene(room.layout, CampusGeometry.tile_center(room.layout, row[0], row[1]))
		var b := CampusGeometry.to_scene(room.layout, CampusGeometry.tile_center(room.layout, row[2], row[3]))
		camera.position = Vector3(a.x, 1.55, a.y)
		camera.look_at(Vector3(b.x, 1.40, b.y))
		for _i in 10: await process_frame
		await RenderingServer.frame_post_draw
		result.frames.append(view.get_texture().get_image())
	view.queue_free()
	return result


func _compare_collision(before: Node3D, after: Node3D, tier: int) -> void:
	var baseline := await _inspect_campus(before, tier, false)
	var candidate := await _inspect_campus(after, tier, false)
	_expect(baseline.doors == candidate.doors, "Room door bindings differ at Q%d" % tier)
	_expect(baseline.samples == candidate.samples, "Room collision rays differ at Q%d" % tier)


func _compare_frames() -> void:
	for tier in CampusData.MODEL_TIERS:
		for row: Array in CAMERAS[_room]:
			var suffix := "-q%d-%s.png" % [tier, row[4]]
			var before := Image.load_from_file(_folder + "baseline" + suffix)
			var after := Image.load_from_file(_folder + "candidate" + suffix)
			if before == null or after == null or before.is_empty() or before.get_size() != after.get_size():
				_expect(false, "Frame missing or size differs at Q%d %s" % [tier, row[4]])
				continue
			if before.get_data() == after.get_data() and before.get_format() == after.get_format(): continue
			var changed := 0
			for y in before.get_height():
				for x in before.get_width():
					changed += int(before.get_pixel(x, y) != after.get_pixel(x, y))
			_expect(changed == 0, "Frame differs at Q%d %s (%d pixels)" % [tier, row[4], changed])
	print("CLASSROOM FRAMES: %d compared, %d failures" % [CampusData.MODEL_TIERS.size() * CAMERAS[_room].size(), failures])


func _pack(side: String, scenes: Array[String], geometry: Array[String]) -> int:
	var path := ProjectSettings.globalize_path(_folder + side + ".pck")
	var packer := PCKPacker.new()
	if packer.pck_start(path) != OK:
		_expect(false, "Could not create " + side + " PCK")
		return 0
	for tier in scenes.size():
		var output := _folder + ("capture-%d.delta" if scenes[tier].ends_with(".delta") else "capture-%d.scn") % tier
		_expect(packer.add_file(output, ProjectSettings.globalize_path(scenes[tier])) == OK,
			"Could not pack classroom scene " + scenes[tier])
	for source: String in geometry:
		_expect(packer.add_file(source, ProjectSettings.globalize_path(source)) == OK, "Could not pack " + source)
	if packer.flush() != OK:
		_expect(false, "Could not finish " + side + " PCK")
		return 0
	var file := FileAccess.open(path, FileAccess.READ)
	_expect(file != null, "Could not read " + side + " PCK")
	return file.get_length() if file != null else 0


func _write_native(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null or bytes.is_empty(): return false
	return file.store_buffer(bytes)


func _load_native(path: String, common: String) -> PackedScene:
	var bytes := NativeRange.restore(FileAccess.get_file_as_bytes(common), FileAccess.get_file_as_bytes(path))
	# Use the real resource loader. The experimental file is private to this
	# process, never replaces a shipped scene, and is discarded after loading.
	var temp := "user://range-%d.scn" % OS.get_process_id()
	if not _write_native(temp, bytes): return null
	var scene := ResourceLoader.load(temp, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
	return scene


func _scan_ranges(output: String) -> void:
	var rows := {}
	var before := 0
	var after := 0
	var matched := 0
	for file in DirAccess.get_files_at(CampusData.SCENE_DIR):
		if not file.ends_with(".glb"): continue
		var scene_id := file.get_basename()
		var ids := []
		var total := 0
		for tier in CampusData.MODEL_TIERS:
			var file_info := ConfigFile.new()
			var path := CampusData.scene_path(scene_id, tier)
			if file_info.load(path + ".import") != OK:
				_expect(false, "No import data for " + path)
				return
			var remap: String = file_info.get_value("remap", "path")
			var compact := RSCC.compact(FileAccess.get_file_as_bytes(remap))
			if compact.has("error"):
				_expect(false, "Unreadable compressed scene " + remap)
				return
			ids.append(compact.data)
			total += compact.data.size()
		var pair := NativeRange.split(ids[1], ids[2])
		var saved := 0
		if not pair.is_empty():
			for tier in SHARED_TIERS:
				var delta: PackedByteArray = pair.first if tier == 1 else pair.second
				var restored := NativeRange.restore(pair.common, delta)
				_expect(RSCC.unpack(restored).get("data") == RSCC.unpack(ids[tier]).data,
					"Native round trip failed for %s Q%d" % [scene_id, tier])
				saved += ids[tier].size() - delta.size()
			saved -= pair.common.size()
			matched += 1
		before += total
		after += total - saved
		rows[scene_id] = {"compact": total, "saved": saved, "shared_raw": pair.get("bytes", 0)}
	_expect(not rows.is_empty(), "Empty native scene inventory")
	var report := {"before": before, "after": after, "matched": matched, "checked": rows.size(),
		"tiers": CampusData.MODEL_TIERS, "shared_tiers": SHARED_TIERS, "failures": failures}
	print("NATIVE RANGES: ", JSON.stringify(report))
	report["rooms"] = rows
	var handle := FileAccess.open(output, FileAccess.WRITE)
	if handle == null:
		_expect(false, "Cannot write range inventory")
		return
	handle.store_string(JSON.stringify(report, "\t") + "\n")


func _test_native_ranges() -> void:
	var base: Array[String] = []
	var trial: Array[String] = []
	var bank: Array[String] = []
	for tier in CampusData.MODEL_TIERS:
		var source := CampusData.scene_path(_room, tier)
		var model := (ResourceLoader.load(source, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate() as Node3D
		var path := _folder + "baseline-%d.scn" % tier
		_save_scene(model, path)
		model.free()
		base.append(path)
		trial.append(path)
	var a := FileAccess.get_file_as_bytes(base[1])
	var b := FileAccess.get_file_as_bytes(base[2])
	var pair := NativeRange.split(a, b)
	if not pair.is_empty():
		var common := _folder + "common.bin"
		bank.append(common)
		_expect(_write_native(common, pair.common), "Could not save shared interval")
		for tier in SHARED_TIERS:
			trial[tier] = _folder + "tier-%d.delta" % tier
			var delta: PackedByteArray = pair.first if tier == 1 else pair.second
			_expect(_write_native(trial[tier], delta), "Could not save unique data")
			var restored := NativeRange.restore(pair.common, delta)
			_expect(RSCC.unpack(restored).get("data") == RSCC.unpack(a if tier == 1 else b).data,
				"Restored native byte stream differs at Q%d" % tier)
	for tier in CampusData.MODEL_TIERS:
		var before := (ResourceLoader.load(base[tier], "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate() as Node3D
		var after_scene: PackedScene
		if trial[tier] == base[tier]:
			after_scene = ResourceLoader.load(trial[tier], "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
		else:
			after_scene = _load_native(trial[tier], bank[0])
		if after_scene == null:
			_expect(false, "Failed to restore Q%d" % tier)
			before.free()
			return
		var after := after_scene.instantiate() as Node3D
		_expect(_snapshot(before) == _snapshot(after), "Restored materials or geometry differ")
		await _compare_collision(before, after, tier)
	var original := _pack("baseline", base, [])
	var changed := _pack("candidate", trial, bank)
	print("CLASSROOM SHARE: " + JSON.stringify({"room": _room, "shared_raw_bytes": pair.get("bytes", 0),
		"baseline_pck_bytes": original, "candidate_pck_bytes": changed, "failures": failures}))


func _capture_existing(side: String) -> void:
	if side not in ["baseline", "candidate"] or DisplayServer.get_name() == "headless":
		_expect(false, "Use --capture=baseline or --capture=candidate in a rendered window")
		return
	if not ProjectSettings.load_resource_pack(ProjectSettings.globalize_path(_folder + side + ".pck")):
		_expect(false, "Generate the room packages before capturing them")
		return
	for tier in CampusData.MODEL_TIERS:
		var fixture := _folder + "capture-%d.scn" % tier
		var packed: PackedScene
		var delta := _folder + "capture-%d.delta" % tier
		if side == "candidate" and FileAccess.file_exists(delta):
			packed = _load_native(delta, _folder + "common.bin")
		else:
			packed = ResourceLoader.load(fixture, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		if packed == null:
			_expect(false, "Could not load " + fixture)
			return
		var model := packed.instantiate() as Node3D
		_hydrate(model)
		var snapshot := await _inspect_campus(model, tier, true)
		for index in snapshot.frames.size():
			var frame: Image = snapshot.frames[index]
			_expect(frame.save_png(_folder + "%s-q%d-%s.png" % [side, tier, CAMERAS[_room][index][4]]) == OK,
				"Could not save the fixture frame")


func _run() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--scan-ranges="):
			_scan_ranges(argument.trim_prefix("--scan-ranges="))
			quit(int(failures > 0))
			return
		if not argument.begins_with("--room="): continue
		_room = argument.trim_prefix("--room=")
		if not CAMERAS.has(_room):
			printerr("Unknown B2 fixture")
			quit(1)
			return
		if _room != "teach1": _folder = "res://build/mesh-share-" + _room + "/"
	var native_ranges := OS.get_cmdline_user_args().has("--native-ranges")
	if native_ranges: _folder = "res://build/native-range-" + _room + "/"
	_scratch = _folder + "signature.res"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_folder))
	if not FileAccess.file_exists("res://build/.gdignore"):
		FileAccess.open("res://build/.gdignore", FileAccess.WRITE).close()
	_space = CampusSpace.new(CampusData.rooms(), CampusData.layout("out"), CampusData.campus())
	for argument: String in OS.get_cmdline_user_args():
		if argument == "--compare-frames":
			_compare_frames()
			quit(int(failures > 0))
			return
		if argument.begins_with("--capture="):
			await _capture_existing(argument.trim_prefix("--capture="))
			quit(int(failures > 0))
			return
	if native_ranges:
		await _test_native_ranges()
		quit(int(failures > 0))
		return
	var roots := []
	var groups := {}
	var base_size := 0
	var bank_size := 0
	var floor_size := 0
	var shared := 0
	var baseline_files: Array[String] = []
	var candidate_files: Array[String] = []
	var geometry_files: Array[String] = []
	var baseline_sizes := []
	var original_mesh_ids := {}
	for tier in CampusData.MODEL_TIERS:
		var path := CampusData.scene_path(_room, tier)
		var model := (ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate() as Node3D
		roots.append(model)
		var base := _folder + "baseline-%d.scn" % tier
		baseline_files.append(base)
		baseline_sizes.append(_save_scene(model, base))
		base_size += int(baseline_sizes.back())
		if tier not in SHARED_TIERS: continue
		for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if not node.mesh is ArrayMesh or node.mesh.resource_local_to_scene: continue
			var mesh := _geometry(node.mesh)
			var key := _signature(mesh)
			if not groups.has(key): groups[key] = {"mesh": mesh, "tiers": {}, "nodes": []}
			groups[key].tiers[tier] = true
			groups[key].nodes.append(node)
	for key: String in groups:
		var group: Dictionary = groups[key]
		if group.tiers.size() < 2: continue
		# Sharing this group changes two corridor pixels in an independent process.
		if group.nodes.any(func(node: MeshInstance3D) -> bool: return node.name == CORRIDOR_MESH): continue
		shared += 1
		var path := _folder + "geometry-" + key + ".res"
		bank_size += _save(group.mesh, path)
		geometry_files.append(path)
		var geometry := ResourceLoader.load(path, "ArrayMesh") as ArrayMesh
		for node: MeshInstance3D in group.nodes:
			var original: Mesh = node.mesh
			if not original_mesh_ids.has(original):
				original_mesh_ids[original] = original_mesh_ids.size()
			var materials: Array[Material] = []
			for slot in original.get_surface_count(): materials.append(original.surface_get_material(slot))
			node.mesh = geometry
			node.set_meta(MATERIALS, [original_mesh_ids[original], materials])
	for tier in CampusData.MODEL_TIERS:
		var candidate: String = baseline_files[tier]
		if tier in SHARED_TIERS:
			candidate = _folder + "candidate-%d.scn" % tier
			floor_size += _save_scene(roots[tier], candidate)
		else:
			floor_size += int(baseline_sizes[tier])
		candidate_files.append(candidate)
		var before := (ResourceLoader.load(baseline_files[tier], "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate() as Node3D
		var after := (ResourceLoader.load(candidate, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate() as Node3D
		_hydrate(after)
		var before_state := _snapshot(before)
		var after_state := _snapshot(after)
		if before_state != after_state:
			for key: String in before_state:
				if before_state[key] == after_state.get(key, []): continue
				var a: Array = before_state[key]
				var b: Array = after_state.get(key, [])
				print("Q%d %s original/candidate: %s" % [tier, key, [a.size(), b.size(), a[0] == b[0], a[1] == b[1], a[2] == b[2]] if not b.is_empty() else []])
				break
		_expect(before_state == after_state, "Mesh or transform differs after reloading Q%d" % tier)
		await _compare_collision(before, after, tier)
		roots[tier].free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_scratch))
	var baseline_pack := _pack("baseline", baseline_files, [])
	var candidate_pack := _pack("candidate", candidate_files, geometry_files)
	print("CLASSROOM SHARE: " + JSON.stringify({"room": _room, "identical_geometries": shared, "baseline_bytes": base_size,
		"scene_bytes": floor_size, "bank_bytes": bank_size, "total_bytes": floor_size + bank_size,
		"saved_bytes": base_size - floor_size - bank_size, "baseline_pck_bytes": baseline_pack,
		"candidate_pck_bytes": candidate_pack, "failures": failures}))
	quit(int(failures > 0))
