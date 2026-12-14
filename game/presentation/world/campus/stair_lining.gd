class_name StairLining
extends RefCounted
## The floor GLBs omit S tiles and the stair GLBs start their front wall at z=-1.2.
## Each region owns its side of the shared threshold so previews can still be clipped there.

const THRESHOLD := CampusPortals.THRESHOLD_Z
const FRONT := CampusPortals.SHAFT_FRONT - 0.14
const HALF_TILE := CampusGeometry.TTILE * CampusGeometry.U2M * 0.5
const OUTER_HALF_WIDTH := HALF_TILE * 2.0
const DOOR_HALF := CampusPortals.DOOR_HALF
const SHAFT_WALL_DEPTH := 0.14
const WALL_HEIGHT := 3.0
const CLEAR_HEIGHT := 2.30
## The plaster albedo used by the exported staircases.
const PLASTER := preload("res://assets/campus/textures/17dd50066a40793f.png")


static func shaft_panels(stair: Dictionary) -> Array[AABB]:
	var rise := float(stair.rise)
	var levels: Array = stair.rooms
	var height := (levels.size() - 1) * rise + WALL_HEIGHT
	var panels: Array[AABB] = []
	var half_width := minf(OUTER_HALF_WIDTH, CampusPortals.stair_half_width(stair) + .14)
	for x: float in [-half_width, DOOR_HALF]:
		panels.append(AABB(Vector3(x, 0, THRESHOLD), Vector3(half_width - DOOR_HALF, height, FRONT - THRESHOLD)))
	for level in levels.size():
		if levels[level] == "out": continue
		var top := WALL_HEIGHT if level == levels.size() - 1 else rise
		panels.append(AABB(Vector3(-DOOR_HALF, level * rise + CLEAR_HEIGHT, THRESHOLD),
			Vector3(DOOR_HALF * 2.0, top - CLEAR_HEIGHT, FRONT - THRESHOLD)))
	return panels


static func floor_headers(doorways: Array[Dictionary]) -> Array[AABB]:
	var panels: Array[AABB] = []
	for door: Dictionary in doorways:
		var center: Vector2 = door.center
		var normal: Vector2 = door.normal
		var lateral: Vector2 = door.lateral
		var a := center - normal * HALF_TILE - lateral * DOOR_HALF
		var b := center + lateral * DOOR_HALF
		var start := a.min(b)
		var size := (b - a).abs()
		panels.append(AABB(Vector3(start.x, CLEAR_HEIGHT, start.y), Vector3(size.x, WALL_HEIGHT - CLEAR_HEIGHT, size.y)))
	return panels


static func floor_jambs(doorways: Array[Dictionary]) -> Array[AABB]:
	var panels := floor_headers(doorways)
	for door: Dictionary in doorways:
		var threshold: Vector2 = door.center
		var normal: Vector2 = door.normal
		var lateral: Vector2 = door.lateral
		for side: float in [-1.0, 1.0]:
			var a := threshold - normal * HALF_TILE + lateral * side * DOOR_HALF
			var b := threshold + lateral * side * OUTER_HALF_WIDTH
			var start := a.min(b)
			var size := (b - a).abs()
			panels.append(AABB(Vector3(start.x, 0, start.y), Vector3(size.x, WALL_HEIGHT, size.y)))
	return panels


static func add_to_model(model: Node3D, id: String) -> void:
	var stair := CampusPortals.stair_config(CampusData.campus().stair_layout, id)
	var panels := shaft_panels(stair) if not stair.is_empty() else floor_jambs(CampusData.rules().stair_doorways(id))
	if panels.is_empty(): return
	var plaster := StandardMaterial3D.new()
	plaster.albedo_color = Color("b0b3ac")
	plaster.albedo_texture = PLASTER
	plaster.roughness = 1.0
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(plaster)
	var box := BoxMesh.new()
	for panel: AABB in panels:
		box.size = panel.size
		var arrays := box.get_mesh_arrays()
		for index: int in arrays[Mesh.ARRAY_INDEX]:
			var normal: Vector3 = arrays[Mesh.ARRAY_NORMAL][index]
			var point: Vector3 = panel.get_center() + arrays[Mesh.ARRAY_VERTEX][index]
			# Tile plaster in metres; the long shaft faces span several storeys.
			var uv := Vector2(point.x if absf(normal.z) > 0.5 else point.z, -point.y)
			if absf(normal.y) > 0.5: uv = Vector2(point.x, point.z)
			surface.set_uv(uv * 0.65)
			surface.set_normal(normal)
			surface.add_vertex(point)
	surface.index()
	var lining := MeshInstance3D.new()
	lining.name = "StairEntranceLining"
	lining.mesh = surface.commit()
	model.add_child(lining)


static func has_landing_cuts(id: String) -> bool:
	return id.begins_with("admin") or id.begins_with("lab") or id in CampusSpace.UPPER_WALK_ROOMS


## Shared by the resident model and previews. The imported floor still has a
## solid outer wall here. Remove only the opening, keeping its slab and lintel.
static func fit_landings(model: Node3D, id: String) -> void:
	if id == "lift_admin":
		_indicator(model, Vector3(.61, 1.78, -.88), 0)
		return
	if not has_landing_cuts(id): return
	var plan := prepare_landings(model, id)
	if not plan.cuts.is_empty(): CampusShell.carve_boxes(model, plan.cuts)
	finish_landings(model, plan)


static func prepare_landings(model: Node3D, id: String) -> Dictionary:
	var room := CampusData.layout(id)
	if id == "admin2":
		var door := CampusGeometry.to_scene(room,CampusGeometry.tile_center(room,21,16))
		_plate(model,Vector3(door.x,2.48,door.y+.57),"学工处")
		var letter := CampusGeometry.to_scene(room,CampusGeometry.tile_center(room,20,1))
		_metal(model,Vector3(letter.x,1.42,letter.y-.473),Vector3(.21,.27,.014),Color("dec896"))
		_metal(model,Vector3(letter.x,1.545,letter.y-.46),Vector3(.07,.039,.02),Color("99835c"))
	if id == "lab1":
		var bin := CampusGeometry.to_scene(room,CampusGeometry.tile_center(room,43,16))
		var base := Vector3(bin.x,0,bin.y-.38)
		_metal(model, base+Vector3(0,.79,0),Vector3(.45,.39,.18),Color("344841"))
		_metal(model, base+Vector3(0,.99,0),Vector3(.46,.04,.20),Color("839389"))
		for i in 4:
			_metal(model,base+Vector3(.064*i-.12,1.01+.015*(i%3),.004*i),Vector3(.07,.05,.11),Color("d8cdb0"))
		_plate(model,base+Vector3(-2,2.48,-.08),"洗手间")
	var cuts: Array[AABB] = []
	# Keep the older GLBs and the Android fallback on the same portal as physics.
	# A lab needs plaster returns. The open teaching gallery only loses its rail.
	var walk := Vector3.ZERO
	var half := 0.0
	if id in CampusSpace.UPPER_WALK_ROOMS:
		for door: Dictionary in CampusData.rules().link_doorways(id):
			if door.edge != "s": continue
			var edge: Vector2 = door.center
			walk = Vector3(edge.x, 0, edge.y)
			half = door.half
			if room.host == "lab":
				# Cut a narrow margin for the jambs. Preserve the slab and ceiling.
				cuts.append(AABB(walk + Vector3(-half - .10, .005, -CampusSpace.WALK_INSET),
					Vector3(2 * (half + .10), 2.85, CampusSpace.WALK_INSET + .06)))
			else:
				cuts.append(CampusSpace.walk_opening(edge, half))
			break
	var stairs := Vector3.ZERO
	for door: Dictionary in CampusData.rules().stair_doorways(id):
		var p: Vector2 = door.center
		if room.host != "teach" and p.x > 0:
			stairs = Vector3(p.x, 0, p.y - .5)
			cuts.append(AABB(stairs + Vector3(-1.84, .008, -.39), Vector3(3.68, 2.83, 1.55)))
	var at := Vector3.ZERO
	if room.host == "admin":
		var lift := CampusData.lift_geometry()
		var landing := CampusGeometry.to_scene(room, lift.world(id, ElevatorModule.GEO.landing, 0))
		at = Vector3(landing.x, 0, landing.y)
		cuts.append(AABB(at + Vector3(-1.36, .008, -.47), Vector3(2.72, 2.83, 1.54)))
	return {"cuts": cuts, "stairs": stairs, "at": at, "room": room, "walk": walk, "half": half}


static func finish_landings(model: Node3D, plan: Dictionary) -> void:
	var stairs: Vector3 = plan.stairs
	var at: Vector3 = plan.at
	var room: Dictionary = plan.room
	var walk: Vector3 = plan.walk
	var half: float = plan.half
	if half > 0 and room.host == "lab":
		_reface(model, walk + Vector3.FORWARD * .97, half + .10, half, CampusSpace.WALK_HEIGHT)
	elif half > 0:
		# End the cut handrail on posts just outside the clear opening.
		for side in [-1, 1]:
			var post := walk + Vector3(side * (half + .045), 0, -.92)
			_metal(model, post + Vector3.UP * .552, Vector3(.092, 1.104, .18), Color("49423d"))
			_metal(model, post + Vector3.UP * .082, Vector3(.095, .164, .193), Color("736f64"))
	if stairs != Vector3.ZERO:
		_reface(model, stairs, 1.84, .85, 2.3)
		_metal(model, stairs + Vector3(0, -.016, .98), Vector3(1.69, .058, 2.07), Color("736f64"))
		var sign := Label3D.new()
		sign.text = "东楼梯    %dF" % int(room.floor)
		sign.font = preload("res://content/fonts/interface_font.tres")
		sign.font_size = 46
		sign.pixel_size = .0028
		sign.rotation.y = PI
		sign.position = stairs + Vector3(0, 2.52, -.12)
		_metal(model, stairs + Vector3(0, 2.52, -.08), Vector3(1.32, .30, .06), Color("18342f"))
		model.add_child(sign)
	if room.host != "admin": return
	_reface(model, at + Vector3(0, 0, -.10), 1.36, .47, 2.4)
	CampusWorld._car_leaves(model, at)
	_metal(model, at + Vector3(0, 2.51, -.18), Vector3(1.26, .22, .11), Color("182428"))
	_indicator(model, at + Vector3(0, 2.51, -.241), PI)
	for side: int in [-1, 1]:
		_metal(model, at + Vector3(side * .55, 1.2, -.18), Vector3(.16, 2.4, .11), Color("81847c"))
	_metal(model, at + Vector3(.82, 1.18, -.18), Vector3(.14, .30, .065), Color("212328"))
	_metal(model, at + Vector3(.82, 1.18, -.22), Vector3(.075, .075, .02), Color("ecb57c"))


static func _plate(model: Node3D, at: Vector3, text: String) -> void:
	_metal(model,at,Vector3(1.02,.29,.07),Color("203d39"))
	var sign := Label3D.new()
	sign.font = preload("res://content/fonts/interface_font.tres")
	sign.text = text
	sign.pixel_size = .003
	sign.font_size = 48
	sign.position = at + Vector3(0,0,.04)
	model.add_child(sign)


static func _reface(model: Node3D, at: Vector3, half: float, gap: float, height: float) -> void:
	# Replace the entire window bay so no clipped curtains hang in a doorway.
	var plaster := Color("aca89c")
	for side: int in [-1, 1]:
		var x := (half + gap) * .5 * side
		_metal(model, at + Vector3(x, 1.43, .47), Vector3(half - gap, 2.86, 1.0), plaster)
		_metal(model, at + Vector3(x, .326, -.044), Vector3(half - gap, .652, .04), Color("456254"))
		_metal(model, at + Vector3(x, .05, -.069), Vector3(half - gap, .10, .024), Color("454847"))
	_metal(model, at + Vector3(0, (height + 2.86) * .5, .47), Vector3(2 * gap, 2.86 - height, 1.0), plaster)


static func _metal(model: Node3D, at: Vector3, size: Vector3, color: Color) -> void:
	var surface := StandardMaterial3D.new()
	surface.albedo_color = color
	surface.roughness = .53
	surface.metallic = .32
	if color in [Color("aca89c"), Color("456254"), Color("454847"), Color("736f64")]:
		surface.albedo_texture = PLASTER
		surface.uv1_triplanar = true
		surface.uv1_world_triplanar = true
		surface.uv1_scale = Vector3.ONE * .64
		surface.roughness = .94
		surface.metallic = 0
	var box := BoxMesh.new()
	box.size = size
	box.material = surface
	var node := MeshInstance3D.new()
	node.mesh = box
	node.position = at
	model.add_child(node)


static func _indicator(model: Node3D, at: Vector3, yaw: float) -> void:
	var label := Label3D.new()
	label.name = "LandingIndicator"
	label.text = "01 F"
	label.modulate = Color("f2c893")
	label.font_size = 44
	label.pixel_size = .0026
	label.position = at
	label.rotation.y = yaw
	model.add_child(label)


## A closed outer skin stays visible when nearby interiors are unloaded.
## It wraps the wall thickness, never the landing or either flight.
static func towers(model: Node3D, space: CampusSpace) -> void:
	for id: String in CampusSpace.SECONDARY_STAIRS:
		var stair := CampusPortals.stair_config(space.campus.stair_layout, id)
		if stair.is_empty(): continue
		var tower := Node3D.new()
		tower.name = "Exterior_" + id
		tower.transform = space.frame(id)
		model.add_child(tower)
		var height: float = (stair.rooms.size() - 1) * float(stair.rise) + WALL_HEIGHT
		var half := CampusPortals.stair_half_width(stair) + .12
		for side: int in [-1, 1]:
			_metal(tower, Vector3(half * side, height * .5, 3.04), Vector3(.10, height, 8.64), Color("704539"))
			_metal(tower, Vector3(.96 * side, height * .5, -1.99), Vector3(.08, height, 1.50), Color("704539"))
			_metal(tower, Vector3((half + .95) * .5 * side, height * .5, -1.30), Vector3(half - .95, height, .1), Color("704539"))
		_metal(tower, Vector3(0, height * .5, 7.32), Vector3(half * 2, height, .08), Color("694036"))
		_metal(tower, Vector3(0, height + .07, 2.2), Vector3(half * 2 + .16, .14, 10.42), Color("666861"))
		for floor_index in stair.rooms.size():
			var base: float = floor_index * float(stair.rise)
			_metal(tower, Vector3(0, base + 2.86, 7.38), Vector3(half * 2, .16, .09), Color("988e7c"))
			_metal(tower, Vector3(0, base + 1.65, 7.38), Vector3(2.9, 1.34, .055), Color("243035"))
			for x: float in [-1.46, -.49, .49, 1.46]:
				_metal(tower, Vector3(x, base + 1.65, 7.43), Vector3(.065, 1.4, .055), Color("666861"))
