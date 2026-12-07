class_name CampusArchitecture
extends RefCounted
## Shared art for the playable campus, streamed neighbours and menu photograph.
const COURTYARD_PATH := "res://assets/campus/architecture/courtyard.glb"
const COURTYARD_LOW_PATH := "res://assets/campus/architecture/courtyard_low.glb"
const TREE_BARK_PATH := "res://assets/campus/architecture/tree_bark.glb"
const TEACHER_COMPUTER := "res://assets/campus/props/teacher_computer.glb"
const TERMINAL_CONTROLS := "res://assets/campus/props/terminal_controls.glb"
const TEACHER_TABLETOP := Vector3(-.055,.93,.155)
const GALLERY := preload("res://assets/campus/architecture/gallery.glb")
const ORANGE_WALK := preload("res://assets/campus/architecture/orange_walk.glb")
const FURNITURE := preload("res://assets/campus/architecture/furnishings.glb")
const COURTYARD_COLLISION := preload("res://assets/campus/architecture/courtyard_collision.tscn")
# The desk moves towards the board so a seated student's sleeves clear the near edge.
const DESK_SETBACK := CampusGeometry.CLASSROOM_DESK_SETBACK
const DESK_DEPTH := .44
const SURFACE_SLOTS := preload("res://game/presentation/world/campus/campus_surface_slots.gd")


static func bridge_scene(id: String) -> PackedScene:
	return ORANGE_WALK if id == "link2" else GALLERY


static func refit(model: Node3D, id: String) -> Node3D:
	# A raw GLB recovered on Android bypasses the Godot editor importer.
	var source := model.scene_file_path
	if source == "": source = CampusData.MOBILE_SCENE_DIR + id + ".glb"
	SURFACE_SLOTS.prepare(model, source)
	if id in CampusSpace.BRIDGES and id != "link2_1":
		var bridge := bridge_scene(id).instantiate() as Node3D
		# Keep the game's two ceiling-mounted emergency signs and their live faces.
		for old: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			var bounds := old.get_aabb()
			if bounds.position.y < 2.5 or bounds.end.y > 2.97 or bounds.size.x > 1.2: continue
			var local := CampusShell._transform(old, model)
			old.owner = null
			old.get_parent().remove_child(old)
			old.transform = local
			bridge.add_child(old)
		model.free()
		return bridge
	if id.begins_with("teach") or id.begins_with("dorm") or id in ["lab1", "lab2", "lab3", "canteen1", "trash1"]:
		_fit_furniture(model, id)
	if id in ["lab3","admin3"]:
		for frame: Transform3D in _grid_frames(CampusData.layout(id),"D").values():
			var controls := (load(TERMINAL_CONTROLS) as PackedScene).instantiate() as Node3D
			controls.transform = frame
			model.add_child(controls)
	return model


## The exported furniture is split by material and render cell. Components of a
## single furniture piece share its frame; books, actors and signs have their own.
static func _fit_furniture(model: Node3D, id: String) -> void:
	var room := CampusData.layout(id)
	var library := FURNITURE.instantiate() as Node3D
	var fittings := Node3D.new()
	fittings.name = "Furnishings"
	var groups := {}
	var table_textures := {}
	for source: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var extras: Dictionary = source.get_meta("extras", {})
		if not extras.has("wdfz_instances"): continue
		var xf := Marshalls.base64_to_raw(extras.wdfz_instances).to_float32_array()
		var first := Vector3(xf[9], xf[10], xf[11])
		if id.begins_with("dorm") and (absf(first.y-.3)<.02 or absf(first.y-1.38)<.02):
			var material := source.mesh.surface_get_material(0) as BaseMaterial3D
			# The old pack placed the mattress/quilt separately above each bed frame.
			if material and material.get_meta(SURFACE_SLOTS.SLOT,"") in ["G01","G02"] and _furniture_at(room,Vector3(first.x,0,first.z)) == "Bunk":
				source.free()
				continue
		var kind := _furniture_at(room, first)
		if kind.is_empty(): continue
		if kind == "CanteenTable":
			var old := source.mesh.surface_get_material(0) as BaseMaterial3D
			if old != null: table_textures[old.albedo_texture] = true
		if not groups.has(kind): groups[kind] = {}
		var places: Dictionary = groups[kind]
		for i in range(0, xf.size(), 12):
			var origin := Vector3(xf[i+9], xf[i+10], xf[i+11])
			places[origin] = Transform3D(Vector3(xf[i], xf[i+1], xf[i+2]), Vector3(xf[i+3], xf[i+4], xf[i+5]),
				Vector3(xf[i+6], xf[i+7], xf[i+8]), origin)
		source.free()
	if id == "canteen1":
		_complete_canteen(model, room, groups, table_textures)
	elif id == "trash1":
		var station := Vector3(-4.92, 0, 2.80)
		groups["CleaningStation"] = {station: Transform3D(Basis(Vector3.UP,PI*.5), station)}
	elif id == "lab3":
		groups["Workstation"] = _grid_frames(room, "n")
		for frame: Transform3D in _grid_frames(room, "K").values():
			var computer := (load(TEACHER_COMPUTER) as PackedScene).instantiate() as Node3D
			computer.name = "TeacherComputer"
			computer.transform = frame.translated_local(TEACHER_TABLETOP)
			fittings.add_child(computer)
	if groups.has("ChemistryBench"):
		var hoods := {}
		for at: Vector3 in groups["ChemistryBench"]:
			# Each pair of bench rows shares the overhead installation.
			var row := floori(at.z + float(room.rows)*.5)
			if row % 4 == 2: hoods[at] = groups["ChemistryBench"][at]
		groups["Extractor"] = hoods
	for kind: String in groups:
		var template := library.find_child(kind, true, false) as MeshInstance3D
		var places: Dictionary = groups[kind]
		if places.is_empty(): continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = template.mesh
		mm.instance_count = places.size()
		var transforms := PackedFloat32Array()
		var index := 0
		for transform: Transform3D in places.values():
			if kind == "Desk": transform.origin -= transform.basis.z * DESK_SETBACK
			mm.set_instance_transform(index, transform)
			var b := transform.basis
			var p := transform.origin
			transforms.append_array(PackedFloat32Array([b.x.x,b.x.y,b.x.z,b.y.x,b.y.y,b.y.z,b.z.x,b.z.y,b.z.z,p.x,p.y,p.z]))
			index += 1
		var batch := MultiMeshInstance3D.new()
		batch.name = kind
		batch.multimesh = mm
		batch.set_meta("campus_transforms", transforms)
		fittings.add_child(batch)
	if fittings.get_child_count() > 0:
		model.add_child(fittings)
	else:
		fittings.free()
	library.free()


static func _grid_frames(room: Dictionary, tile: String) -> Dictionary:
	var places := {}
	for r in int(room.rows):
		for c in int(room.cols):
			if String(room.grid[r]).substr(c, 1) != tile: continue
			var center := CampusGeometry.to_scene(room, CampusGeometry.tile_center(room, c, r))
			var at := Vector3(center.x, 0, center.y)
			places[at] = Transform3D(Basis.IDENTITY, at)
	return places


## Keyboard cap or USB mouth on the specific piece of furniture addressed by
## the rules. The student desktop, teacher's bench and door-access kiosk differ.
static func computer_contact(room: Dictionary, world_point: Vector2, action: String) -> Vector3:
	var offset: Vector3
	match CampusGeometry.tile_at(room,world_point):
		"D":
			offset = Vector3(.27,.80,.311) if action=="usb" else Vector3(.031,1.069,.1355)
		"n": offset = Vector3(.246,.361,.167) if action=="usb" else Vector3(.026,.782,.090)
		"K":
			if room.id!="lab3" or action!="keyboard": return Vector3.INF
			offset = TEACHER_TABLETOP+Vector3(.026,.032,.090)
		_: return Vector3.INF
	var centre := CampusGeometry.to_scene(room,world_point)
	return Vector3(centre.x,0,centre.y)+offset


## Small export cells have individual dining tables baked into a static mesh.
## Remove their original triangles before fitting the same benches as the batched cells.
static func _complete_canteen(model: Node3D, room: Dictionary, groups: Dictionary, textures: Dictionary) -> void:
	var existing: Dictionary = groups.get("CanteenTable", {})
	var tables := _grid_frames(room, "t")
	var holes := {}
	for at: Vector3 in tables:
		if existing.has(at): continue
		var bounds := AABB(at+Vector3(-.45,-.012,-.67), Vector3(.90,.79,1.34))
		for z in range(floori(bounds.position.z), floori(bounds.end.z)+1):
			holes[Vector2i(floori(at.x),z)] = bounds
	if not holes.is_empty():
		for node: MeshInstance3D in model.find_children("canteen1_m*", "MeshInstance3D", true, false):
			var mesh := node.mesh
			var rest := ArrayMesh.new()
			var changed := false
			for surface in mesh.get_surface_count():
				var mat := mesh.surface_get_material(surface) as BaseMaterial3D
				var arrays := mesh.surface_get_arrays(surface)
				if mat != null and textures.has(mat.albedo_texture):
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
					var kept := PackedInt32Array()
					for i in range(0,indices.size(),3):
						var a := verts[indices[i]]
						var hole: AABB = holes.get(Vector2i(floori(a.x),floori(a.z)), AABB())
						if hole.has_volume() and hole.has_point(a) and hole.has_point(verts[indices[i+1]]) and hole.has_point(verts[indices[i+2]]): continue
						kept.append(indices[i])
						kept.append(indices[i+1])
						kept.append(indices[i+2])
					if kept.size() != indices.size():
						changed = true
						if kept.is_empty(): continue
						arrays = CampusShell._compact(arrays,kept)
				rest.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
				rest.surface_set_material(rest.get_surface_count()-1,mat)
			if changed:
				if rest.get_surface_count() == 0: node.free()
				else: node.mesh = rest
	groups["CanteenTable"] = tables
	var kitchen := _grid_frames(room,"k")
	var bays := {}
	for at: Vector3 in kitchen:
		if not kitchen.has(at + Vector3.BACK): bays[at] = kitchen[at]
	groups["ServingBay"] = bays


static func _furniture_at(room: Dictionary, p: Vector3) -> String:
	if absf(p.y) > .015: return ""
	var grid_pos := Vector2(p.x + float(room.cols)*.5, p.z + float(room.rows)*.5)
	var cell := Vector2i(grid_pos.floor())
	if cell.x < 0 or cell.x >= int(room.cols) or cell.y < 0 or cell.y >= int(room.rows): return ""
	var tile := String(room.grid[cell.y]).substr(cell.x, 1)
	var offset := grid_pos - Vector2(cell)
	match tile:
		"d":
			if room.host != "teach" or absf(absf(offset.y-.5)-.11) > .025: return ""
			if absf(offset.x-.4) < .025: return "Desk"
			if absf(offset.x-.8) < .025: return "LanguageChair" if room.floor == 3 else "BlueChair"
		"b":
			if absf(offset.x-.5) < .025 and absf(absf(offset.y-.5)-.39) < .025: return "Bunk"
		"q", "l", "t":
			if offset.distance_to(Vector2(.5,.5)) > .025: return ""
			if tile == "q": return "PhysicsBench"
			if tile == "l": return "ChemistryBench"
			return "CanteenTable"
	return ""


static func add_courtyard(model: Node3D, resident: bool, quality: int = 2) -> void:
	if not resident:
		var space := CampusSpace.new(CampusData.rooms(), CampusData.layout("out"), CampusData.campus())
		# Resident worlds do this in CampusShell.partition and display the actual bridge regions.
		CampusShell.carve_boxes(model, space.bridge_volumes())
		for id: String in CampusSpace.BRIDGES:
			var bridge := CampusData.instantiate_model(id) if id == "link2_1" else bridge_scene(id).instantiate() as Node3D
			if bridge == null: continue
			SceneMaterials.apply(bridge, quality)
			bridge.transform = space.frame(id)
			model.add_child(bridge)
	var use_low := CampusData.tier < 2 and ResourceLoader.exists(COURTYARD_LOW_PATH)
	var asset := load(COURTYARD_LOW_PATH if use_low else COURTYARD_PATH) as PackedScene
	var courtyard := asset.instantiate()
	SceneMaterials.apply(courtyard, quality)
	model.add_child(courtyard)
	set_tree_bark(model, CampusData.tier, quality)


## Raised bark only resolves at walking distance. Each tree has its own Godot
## visibility range; the low geometry tiers never load the additional mesh.
static func set_tree_bark(model: Node3D, tier: int, quality: int) -> void:
	model.set_meta(&"campus_tree_detail", true)
	var bark := model.get_node_or_null("BarkRelief") as Node3D
	if tier < 3 or quality < 3 or RenderingServer.get_current_rendering_method() != "forward_plus":
		if bark: bark.free()
		return
	if bark: return
	bark = (load(TREE_BARK_PATH) as PackedScene).instantiate()
	bark.name = "BarkRelief"
	for tree: MeshInstance3D in bark.find_children("*", "MeshInstance3D", true, false):
		tree.visibility_range_end = 6.5
		tree.visibility_range_end_margin = .7
	SceneMaterials.apply(bark, quality)
	model.add_child(bark)


static func add_courtyard_collision(body: StaticBody3D) -> void:
	var shapes := COURTYARD_COLLISION.instantiate()
	for shape in shapes.get_children():
		shape.owner = null
		shapes.remove_child(shape)
		shape.set_meta("kind", "scenery")
		body.add_child(shape)
	shapes.free()
