extends "res://tests/support/test_suite.gd"
## Rendered geometry and real physics must agree at scene joins. These checks use the exported
## campus models, including the brick wall that used to cut through the east teaching corridor.


func test_clipping() -> void:
	var cube := BoxMesh.new()
	cube.size = Vector3(2, 2, 2)
	var material := StandardMaterial3D.new()
	cube.material = material
	var original := cube.get_faces()
	var mesh := CampusPreview.clip_mesh(cube, Plane(Vector3.RIGHT, 0))
	var faces := mesh.get_faces()
	var beyond := true
	var has_edge := false
	for p: Vector3 in faces:
		beyond = beyond and p.x >= -0.0001
		has_edge = has_edge or absf(p.x) < 0.0001
	check(not faces.is_empty() and beyond and has_edge, "preview cuts crossing triangles exactly at the threshold")
	check(cube.get_faces() == original and mesh.surface_get_material(0) == material, "preview trimming preserves the original mesh and material")
	var arrays := mesh.surface_get_arrays(0)
	var count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	check((arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == count and (arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array).size() == count
		and (arrays[Mesh.ARRAY_TANGENT] as PackedFloat32Array).size() == count * 4, "cut edges preserve aligned normal, UV and tangent attributes")
	check(CampusPreview.clip_mesh(cube, Plane(Vector3.RIGHT, 2.0)).get_surface_count() == 0, "a preview wholly behind the threshold renders nothing")
	var parent := Node3D.new()
	var piece := MeshInstance3D.new()
	piece.mesh = cube
	piece.position = Vector3(0.5, 0, 0)
	parent.add_child(piece)
	parent.rotation.y = PI * 0.5
	CampusPreview.clip(parent, Plane(Vector3.FORWARD, 0))
	var correct := true
	for p: Vector3 in piece.mesh.get_faces():
		correct = correct and (parent.transform * piece.transform * p).z <= 0.0001
	check(correct, "rotated neighbouring buildings clip in the current scene's coordinates")
	parent.free()


func test_instances() -> void:
	var node := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = 3
	var values := PackedFloat32Array()
	for x: float in [-2.0, 0.0, 2.0]:
		values.append_array(PackedFloat32Array([1,0,0,0,1,0,0,0,1,x,0,0]))
	node.multimesh = mm
	node.set_meta("campus_transforms", values)
	node.set_meta("campus_colors", PackedFloat32Array([1,0,0,0,1,0,0,0,1]))
	var facade := Node3D.new()
	var props := node.duplicate() as MultiMeshInstance3D
	facade.add_child(props)
	CampusShell.carve_box(facade, AABB(Vector3(8, 0, 0), Vector3.ONE))
	check(props.multimesh == mm and props.get_child_count() == 0, "a distant doorway leaves an untouched instance batch shared")
	CampusShell.carve_box(facade, AABB(Vector3(-.25, -.25, -.25), Vector3(.5, .5, .5)))
	check(props.multimesh != mm and props.multimesh.instance_count == 2 and props.get_child_count() == 1,
		"only the instance overlapping the doorway becomes a separate mesh")
	check(CampusPreview.instance_transform(props, 0).origin.x == -2 and CampusPreview.instance_transform(props, 1).origin.x == 2
		and props.get_meta("campus_colors") == PackedFloat32Array([1,0,0,0,0,1]), "doorway carving preserves instance order, positions and tints")
	check(node.multimesh.instance_count == 3 and node.get_meta("campus_transforms") == values, "other users of the shared instance batch retain the original transforms")
	facade.free()
	CampusPreview.clip(node, Plane(Vector3.RIGHT, 0))
	check(node.multimesh.instance_count == 1 and node.get_child_count() == 1, "preview keeps the outside instance, clips the crossing one, removes the inside one")
	check(CampusPreview.instance_transform(node, 0).origin == Vector3(2,0,0), "surviving instances retain their real transforms even with a headless renderer")
	var edge := node.get_child(0) as MeshInstance3D
	var colors: PackedColorArray = edge.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	check(not colors.is_empty() and colors[0] == Color.GREEN, "a cut instance keeps its instance tint")
	check(mm.instance_count == 3, "preview filtering never changes the original instance buffer")
	node.free()


## Android can provide an instantiable scene with all the expected facade names
## even when its geometry resources did not decode. Let normal GLB recovery run.
func test_exterior_vertices() -> void:
	var slots := []
	slots.resize(Mesh.ARRAY_MAX)
	# Share one corner. The other common position belongs to two UV islands.
	slots[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.UP, Vector3.RIGHT,
		Vector3.RIGHT, Vector3.UP, Vector3(1, 1, 0)])
	slots[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.UP, Vector2.RIGHT,
		Vector2.RIGHT, Vector2(.25, .5), Vector2.ONE])
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var tangents := PackedFloat32Array()
	for i in 6:
		normals.append(Vector3.FORWARD)
		colors.append(Color.WHITE)
		tangents.append_array(PackedFloat32Array([1, 0, 0, 1]))
	slots[Mesh.ARRAY_NORMAL] = normals
	slots[Mesh.ARRAY_COLOR] = colors
	slots[Mesh.ARRAY_TANGENT] = tangents
	slots[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 3, 4, 5])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, slots)
	var source: Dictionary = mesh.get("_surfaces")[0]
	var optimizer := preload("res://addons/package_optimizer/exterior_vertices.gd")
	for guard: String in ["lods", "format", "index_data", "attribute_data"]:
		var invalid := source.duplicate()
		match guard:
			"lods": invalid.lods = []
			"format": invalid.format = 0
			"index_data": invalid.index_data = PackedByteArray([0, 0, 1, 0, 2, 0, 3, 0, 4, 0, 99, 0])
			"attribute_data": invalid.attribute_data = PackedByteArray()
		var unchanged := invalid.duplicate()
		check(optimizer.compact_surface(invalid) == 0 and invalid == unchanged, "preserve unsupported exterior data: " + guard)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var model := Node3D.new()
	model.add_child(node)
	optimizer.compact(model)
	var result := node.mesh.surface_get_arrays(0)
	check(mesh.get("_surfaces")[0] == source and result[Mesh.ARRAY_VERTEX].size() == 5, "the original surface is immutable and UV splits remain distinct")
	check(result[Mesh.ARRAY_INDEX] == PackedInt32Array([0, 1, 2, 2, 3, 4]) and node.mesh.get_faces() == mesh.get_faces(), "only exact vertices share an index, retaining triangle order")
	var once := node.mesh
	optimizer.compact(model)
	check(node.mesh == once, "repeated compaction leaves an already compact mesh unchanged")
	model.free()


func test_empty_baked_exterior() -> void:
	var model := Node3D.new()
	var paths := {}
	for id: String in ["teach1", "lab1", CampusShell.ROOFLINE]:
		var group := Node3D.new()
		group.name = id
		model.add_child(group)
		group.owner = model
		if id != CampusShell.ROOFLINE: paths[id] = model.get_path_to(group)
	model.set_meta(CampusWorld.BakedExterior.FACADES, paths)
	model.set_meta(CampusWorld.BakedExterior.GEOMETRY, Vector2i(64, 12))
	var scene := PackedScene.new()
	scene.pack(model)
	model.free()
	var exterior := CampusWorld.BakedExterior.restore(scene)
	check(exterior == null, "a native exterior with missing meshes must fall back to the source model")
	if exterior != null: exterior.free()


func _interior_point(room: Dictionary, cell: Vector2, height: float) -> Vector3:
	var point := CampusGeometry.to_scene(room, Vector2(room.ox, room.oy) + (cell + Vector2(.5, .5)) * Vector2(room.tw, room.th))
	return Vector3(point.x, height, point.y)


func test_furnished_interiors() -> void:
	var space := CampusSpace.new(CampusData.rooms(), CampusData.layout("out"), CampusData.campus())
	for spec: Array in [
		["lab2", "lab2:5:15", [Vector2(5,16.6), Vector2(5,3.1)], Vector2(2.6,6.8), 2.30, Vector3(-11.82, 0, -8.12)],
		["admin5", "admin5:5:16", [Vector2(5,17.6), Vector2(5,14.15), Vector2(3.45,13.2), Vector2(3.45,8.6), Vector2(5,7.45)], Vector2(5,4.65), 2.67, Vector3(-2.05, 0, -8.05)],
	]:
		var world := CampusWorld.new()
		world.scene_id = spec[0]
		world.collision_only = true
		root.add_child(world)
		world.set_door_open(spec[1], true)
		var body: PlayerController = preload("res://game/presentation/actors/player.tscn").instantiate()
		body.enabled = false
		root.add_child(body)
		body.position = _interior_point(world.layout, spec[2][0], .05)
		await _frames(2)
		for cell: Vector2 in spec[2].slice(1):
			var destination := _interior_point(world.layout, cell, .05)
			check(body.move_and_collide(destination - body.position) == null, "%s retains a walkable approach to %s" % [world.scene_id, cell])
			check(body.position.distance_to(destination) < .02, "%s approach fits the actual player capsule" % world.scene_id)

		var table := _interior_point(world.layout, spec[3], .05)
		var extents: Array = world.layout.boxes.filter(func(b: Dictionary) -> bool:
			return b.k == "furniture" and absf(float(b.x1) - float(b.x0) - float(spec[4])) < .001)
		check(not extents.is_empty(), "%s exports a full-width tabletop collision" % world.scene_id)
		var pose := {"position": [table.x, table.y, table.z], "yaw": .5, "pitch": -.1}
		var saved := space.resume_pose(world.scene_id, pose)
		check(saved.position != pose.position and saved.yaw == pose.yaw and saved.pitch == pose.pitch,
			"%s moves a saved player clear of new furniture while preserving their view" % world.scene_id)
		var capsule := body.get_node("CollisionShape3D") as CollisionShape3D
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = capsule.shape
		query.collision_mask = 1
		query.transform.origin = Vector3(saved.position[0], saved.position[1], saved.position[2]) + capsule.position
		check(world.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(), "%s restored pose fits the physics capsule" % world.scene_id)

		var buried: Vector3 = spec[5]
		var ground_item := InventoryModule.pack_entry(InventoryModule.STANDARD_PACK, world.scene_id, buried)
		ground_item["uid"] = "item-keep"
		ground_item["contents"] = {"bag": ["key"]}
		var contents: Dictionary = ground_item.contents.duplicate(true)
		CampusSpace.resume_ground_items([ground_item], space.rooms)
		var recovered := Vector3(ground_item.x, ground_item.y, ground_item.z)
		check(recovered != buried and ground_item.uid == "item-keep" and ground_item.contents == contents,
			"%s relocates the pack and keeps its identity and contents" % world.scene_id)
		var eye := recovered + Vector3.UP * CampusGeometry.STANDING_EYE
		check(not world.ground_visible(eye, buried) and world.ground_visible(eye, recovered),
			"%s restores a clear pickup ray to the previously buried item" % world.scene_id)
		CampusSpace.resume_ground_items([ground_item], space.rooms)
		check(Vector3(ground_item.x, ground_item.y, ground_item.z) == recovered,
			"%s does not move a ground item again on a subsequent load" % world.scene_id)
		body.queue_free()
		world.queue_free()
		await _frames(2)


func test_campus_joins() -> void:
	var world := CampusWorld.new()
	world.scene_id = "teach1"
	root.add_child(world)
	await _frames()
	var from := Vector3(24.2, 1.65, 8.5)
	var to := Vector3(26.8, 1.65, 8.5)
	var preview := world.get_node("DoorPreview_out") as Node3D
	world._ensure_door_preview(preview)
	preview.show() # Verify geometry itself, independently of the near-door visibility gate.
	check(not _mesh_hit(preview, from, to) and not _mesh_hit(preview, to, from), "teaching corridor has no one-sided exterior brick wall across its walkable passage")
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1)
	check(world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(), "the repaired corridor retains the original open collision passage")
	var body: PlayerController = preload("res://game/presentation/actors/player.tscn").instantiate()
	root.add_child(body)
	body.position = Vector3(from.x, 0.05, from.z)
	await _frames()
	var hit := body.move_and_collide(to - from)
	check(hit == null and absf(body.position.x - to.x) < 0.01, "the actual player capsule traverses the repaired passage (position %s)" % body.position)
	# Actual interior walls still stop movement from both faces; no global cull/collision override.
	var room := CampusData.layout("teach1")
	var north := CampusGeometry.to_scene(room, CampusGeometry.tile_center(room, 54, 15))
	for direction: float in [-1.0, 1.0]:
		var a := Vector3(north.x, 1.0, north.y + direction * 1.1)
		var b := Vector3(north.x, 1.0, north.y - direction * 1.1)
		check(not world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1)).is_empty(),
			"solid classroom wall blocks from face %s" % direction)
	body.queue_free()
	world.queue_free()
	await _frames()
	# Views of a room must show the same door state before and after entering it.
	world = CampusWorld.new()
	world.scene_id = "out"
	root.add_child(world)
	await _frames()
	var key := "teach1:10:15"
	var first := world.door_previews[0]
	var threshold: Vector2 = first.get_meta("door_threshold")
	world.set_player_scene(Vector3(threshold.x, 0, threshold.y + 11.0))
	var entries: Array = world._preview_doors.get(key, [])
	check(entries.size() == 2, "approaching a portal registers both classroom door variants")
	check(first.visible and world.door_previews.filter(func(model: Node3D) -> bool: return model.visible).size() == 1, "only the closest doorway draws an interior within 12 metres")
	world.set_player_scene(Vector3(threshold.x, 0, threshold.y + 14.0))
	check(first.visible, "a visible doorway stays visible until 15 metres, without flicker at 12 metres")
	world.set_player_scene(Vector3(threshold.x, 0, threshold.y + 16.0))
	check(not first.visible, "distant interiors stop rendering when leaving the entrance")
	for open: bool in [false, true, false]:
		world.apply_doors({key: true} if open else {})
		var agrees := true
		for entry: Dictionary in entries:
			agrees = agrees and (entry["node"] as Node3D).visible == (open == (entry["state"] == "open"))
		check(agrees, "preview door state agrees with saved/current open state: %s" % open)
	world.queue_free()
	await _frames()


## The old geometry had collision but daylight came through laterally at the threshold.
func test_stair_entrances() -> void:
	var space := CampusSpace.new(CampusData.rooms(), CampusData.layout("out"), CampusData.campus())
	for stair: Dictionary in space.campus.stair_layout:
		var world := CampusWorld.new()
		world.scene_id = stair.id
		world.space = space
		world.resident = true
		root.add_child(world)
		await _frames(2)
		var lining := world.get_node_or_null("Model/StairEntranceLining") as MeshInstance3D
		check(lining != null, "the resident shaft has a visible lining: " + String(stair.id))
		if lining != null:
			var mesh := lining.mesh.generate_triangle_mesh()
			for level in stair.rooms.size():
				var eye := Vector3(0, level * float(stair.rise) + 1.58, -2.0)
				for side: float in [-1.0, 1.0]:
					var outside := eye + Vector3.RIGHT * 1.4 * side
					for ray: Array in [[eye, outside], [outside, eye]]:
						var physics := PhysicsRayQueryParameters3D.create(ray[0], ray[1], 1)
						var solid := not world.get_world_3d().direct_space_state.intersect_ray(physics).is_empty()
						check(solid and not mesh.intersect_segment(ray[0], ray[1]).is_empty(), "%s %s side %s has a solid, visible return" % [stair.id, level, side])
				if stair.rooms[level] != "out":
					var below := Vector3(0, level * float(stair.rise) + 2.20, -2.0)
					var above := below + Vector3.UP * .25
					var head := world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(below, above, 1))
					check(not head.is_empty() and not mesh.intersect_segment(below, above).is_empty(), "the doorway lintel meets the baked shaft at 2.30 m")
				var start := Vector3(0, eye.y, -3.2)
				var end := Vector3(0, eye.y, -0.8)
				check(mesh.intersect_segment(start, end).is_empty() and world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(start, end, 1)).is_empty(), "the centre passage stays clear at %s %s" % [stair.id, level])
		world.queue_free()
		await _frames(2)
	var initial_tier := CampusData.tier
	for tier: int in CampusData.tiers_available():
		CampusData.tier = tier
		var floor_model := CampusWorld.build_visual("teach1", tier)
		var lining := floor_model.get_node_or_null("StairEntranceLining") as MeshInstance3D
		check(lining != null, "streamed teaching floor has jambs at tier %d" % tier)
		if lining != null:
			var mesh := lining.mesh.generate_triangle_mesh()
			for door: Dictionary in CampusData.rules().stair_doorways("teach1"):
				var mid: Vector2 = door.center - door.normal * .25
				var a := Vector3(mid.x, 1.58, mid.y)
				var lateral := Vector3(door.lateral.x, 0, door.lateral.y)
				for side: float in [-1.0, 1.0]:
					check(not mesh.intersect_segment(a, a + lateral * side * 1.4).is_empty(), "both teaching entrances have visible floor-side jambs at tier %d" % tier)
		floor_model.free()
	CampusData.tier = initial_tier


## The street facade alone stays clear even when the resident room still draws
## a wall or a knee-high rail. Inspect both sides before and after streaming.
func test_upper_orange_walk() -> void:
	var tier := CampusData.tier
	CampusData.tier = 0
	var campus := CampusResident.new()
	campus.space = CampusSpace.new(CampusData.rooms(), CampusData.layout("out"), CampusData.campus())
	root.add_child(campus)
	campus.set_process(false)
	campus.prepare("out")
	for id: String in ["link2_3", "link2_4"]:
		var bridge := campus.prepare(id)
		var ports := CampusPortals.link_ports(campus.space.campus.campus_link, campus.space.rooms, id)
		check(ports.size() == 2, id + " retains both ends")
		for link: Dictionary in ports:
			var room := campus.prepare(link.peer.room, false)
			var endpoint := CampusGeometry.to_scene(bridge.layout, link.self.p)
			var center := bridge.to_global(Vector3(endpoint.x, 0, endpoint.y))
			var forward := bridge.global_basis * Vector3(link.self.n.x, 0, link.self.n.y)
			var from := center - forward * .80
			var to := center + forward * 1.40
			campus.select(id)
			campus.update_view(from + Vector3.UP * .05)
			var collision := room.get_node("Collision")
			await _frames(2)
			check(room.has_node("ColdGeometry"), "bridge sees unloaded " + room.scene_id)
			_check_walk_sightlines(campus, from, to, room.scene_id + " cold")
			campus.prepare(room.scene_id)
			check(room.geometry_ready and not room.has_node("ColdGeometry") and room.get_node("Collision") == collision,
				"warming " + room.scene_id + " replaces only its visual surfaces")
			_check_walk_sightlines(campus, from, to, room.scene_id + " warm")
			campus.select(room.scene_id)
			campus.update_view(to + Vector3.UP * .05)
			_check_walk_sightlines(campus, to, from, room.scene_id + " reverse")
			for pair: Array in [[link.self, link.peer], [link.peer, link.self]]:
				var port: Dictionary = pair[0]
				var data: Dictionary = campus.space.rooms[port.room]
				var approach: Vector2 = port.p - port.n * (CampusGeometry.TTILE * .5)
				var pose := _campus_pose(data, approach, port.n.angle())
				check(CampusGeometry.tile_at(data, approach) == "." and campus.space.resume_pose(port.room, pose) == pose,
					"saved threshold remains open on " + port.room)
				var crossing := CampusData.rules().crossing(port.room, _campus_pose(data, port.p + port.n * .5, port.n.angle()))
				check(crossing.get("world") == pair[1].room and crossing.get("seamless", false),
					"continuous upper bridge transfer from " + port.room)
	campus.free()
	CampusData.tier = tier


func _check_walk_sightlines(campus: CampusResident, from: Vector3, to: Vector3, label: String) -> void:
	var physics := root.world_3d.direct_space_state
	for offset: float in [-1.0, 0, 1.0]:
		for height: float in [.09, .60, 1.08, 1.65, 2.25]:
			var a := from + Vector3(offset, height, 0)
			var b := to + Vector3(offset, height, 0)
			var ray := PhysicsRayQueryParameters3D.create(a, b, 1)
			check(physics.intersect_ray(ray).is_empty() and not _mesh_hit(campus, a, b) and not _mesh_hit(campus, b, a),
				"%s has no wall, curb or rail at x %.2f h %.2f" % [label, offset, height])
		var foot := from.lerp(to, .58) + Vector3(offset, .20, 0)
		var ground := foot - Vector3.UP * .35
		check(not physics.intersect_ray(PhysicsRayQueryParameters3D.create(foot, ground, 1)).is_empty(),
			"solid bridge footing at " + label)


## A separate room preview cannot reproduce a far facade obstructing a resident room.
func test_resident_doorways() -> void:
	var original_tier := CampusData.tier
	CampusData.tier = 0
	var campus := CampusResident.new()
	campus.space = CampusSpace.new(CampusData.rooms(), CampusData.layout("out"), CampusData.campus())
	campus.nearby_visuals = true
	root.add_child(campus)
	var hall := campus.prepare("teach1")
	var outside := campus.prepare("out")
	for link: String in CampusSpace.BRIDGES: campus.prepare(link)
	var shaft := campus.prepare("stair_teach_e")
	var facade: Node3D = outside.shells.teach1
	var tower: Node3D = outside.shells.stair_teach_e
	campus.select("out")
	campus.update_view(hall.global_transform * Vector3(28, 1.2, 14))
	check(facade.visible and tower.visible, "warm indoor details keep the brick facades visible from the street")
	check(not shaft.get_node("Model").visible, "stairs away from an entrance do not expose interior surfaces outside")
	var gate := CampusLandmarks.point(campus.space.outside, campus.space.campus, "northgate")
	var highest_deck := {}
	for link: String in CampusSpace.BRIDGES:
		var bridge: CampusWorld = campus.regions[link]
		var model := bridge.get_node("Model") as Node3D
		var shell := outside.shells.get(link) as Node3D
		var a := bridge.global_position
		var host: String = bridge.layout.host
		if not highest_deck.has(host) or a.y > highest_deck[host].y:
			highest_deck[host] = a
		campus.select("out")
		campus.update_view(Vector3(gate.x, .05, gate.y))
		check(model.is_visible_in_tree() == CampusResident.permanent_model(link),
			"the distant bridge follows its resident streaming policy: " + link)
		if link in ["link1_1", "link1_3", "link1_4", "link2_3", "link2_4"]:
			var facade_scene := CampusArchitecture.ORANGE_WALK if link.begins_with("link2") else CampusArchitecture.GALLERY
			var source := bridge_source(outside, shell)
			check(not model.is_visible_in_tree() and shell != null and shell.is_visible_in_tree() and source == facade_scene.resource_path,
				"the distant deck uses its own exterior without a visible duplicate room: " + link)
		check(_mesh_hit(model if model.visible else outside, a + Vector3.UP * .05, a - Vector3.UP * .25),
			"the distant view retains a deck on its registered storey: " + link)
		campus.select(link)
		campus.update_view(a + Vector3.UP * .1)
		check(model.is_visible_in_tree() and (shell == null or not shell.visible),
			"entering the bridge shows its full model and hides its street facade: " + link)
		if link in ["link2", "link2_3"]:
			check(not _mesh_hit(model, a + Vector3.UP * 3.03, a + Vector3.UP * 4.2),
				"no pitched roof penetrates the next storey: " + link)
		if bridge.layout.floor > 1:
			check(not _mesh_hit(outside, a + Vector3.UP * .05, a - Vector3.UP * .14),
				"an occupied upper deck does not overlap its distant proxy: " + link)
		check(_mesh_hit(bridge, a - Vector3.UP * .4, a + Vector3.UP * .05)
			or _mesh_hit(bridge, a + Vector3.UP * .05, a - Vector3.UP * .4),
			"the occupied bridge contains a visible floor at foot height: " + link)
		for connection: Dictionary in CampusPortals.link_ports(campus.space.campus.campus_link, campus.space.rooms, link):
			var portal: Dictionary = connection.self
			var center := CampusGeometry.to_scene(bridge.layout, portal.p)
			var outward: Vector2 = portal.n
			var across := Vector2(-outward.y, outward.x)
			for offset: float in [-.8, 0.0, .8]:
				var eye := center + across * offset
				var inside := bridge.to_global(Vector3(eye.x - outward.x, 1.58, eye.y - outward.y))
				var beyond := bridge.to_global(Vector3(eye.x + outward.x, 1.58, eye.y + outward.y))
				check(not _mesh_hit(outside, inside, beyond) and not _mesh_hit(outside, beyond, inside), "exterior faces leave the bridge doorway to %s clear" % connection.peer.room)
	campus.select("out")
	campus.update_view(Vector3(gate.x, .05, gate.y))
	for host: String in highest_deck:
		var top: Vector3 = highest_deck[host]
		# The orange walkway has an authored 4.14 m pitched ridge. Probe
		# both sides of its roof as well as the space above the ridge.
		var clearance := 3.4
		if host == "c2":
			clearance = 4.16
			var roof := outside.shells.get("link2_4") as Node3D
			check(roof != null and _mesh_hit(roof, top + Vector3.UP * 3.4, top + Vector3.UP * clearance),
				"the fourth-floor orange walkway retains its pitched roof")
			for side: float in [-2.2, 2.2]:
				var edge := top + campus.space.frame("link2_4").basis.x * side
				check(not _mesh_hit(outside, edge + Vector3.UP * 3.4, edge + Vector3.UP * 13.0),
					"no phantom deck above the eaves of the orange walkway")
		check(not _mesh_hit(outside, top + Vector3.UP * clearance, top + Vector3.UP * 13.0),
			"no phantom outdoor decks above the highest registered storey of " + host)
	var dining := campus.prepare("canteen1", false)
	var dining_door: Dictionary = campus.space.campus.campus_doors.doors.back()
	var threshold := CampusGeometry.to_scene(dining.layout, CampusGeometry.door_port(dining.layout, dining_door).p)
	for across: float in [-.55, 0.0, .55]:
		var inside := dining.to_global(Vector3(threshold.x + across, 1.58, threshold.y - 1))
		var street := dining.to_global(Vector3(threshold.x + across, 1.58, threshold.y + 1))
		check(not _mesh_hit(outside, street, inside) and not _mesh_hit(outside, inside, street), "the west dining hall entrance is visually open on both sides")
	for spec: Dictionary in campus.space.campus.campus_doors.doors:
		var floor_data: Dictionary = campus.space.rooms[spec["room"]]
		if not floor_data.has("retired_door"): continue
		var floor_world := campus.prepare(spec["room"], false)
		for config: Dictionary in [spec, floor_data["retired_door"]]:
			var portal := CampusGeometry.door_port(floor_data, config)
			var center := CampusGeometry.to_scene(floor_data, portal["p"])
			var normal: Vector2 = portal["n"]
			var change := normal * 1.25
			var from := floor_world.to_global(Vector3(center.x - change.x, 1.58, center.y - change.y))
			var to := floor_world.to_global(Vector3(center.x + change.x, 1.58, center.y + change.y))
			await _frames(2)
			var solid := not floor_world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1)).is_empty()
			var facade_hit := _mesh_hit(outside, from, to) or _mesh_hit(outside, to, from)
			var linked_room := ""
			for link: Dictionary in CampusPortals.link_ports(campus.space.campus.campus_link, campus.space.rooms, spec.room):
				if link.self.n == normal and (link.self.p as Vector2).distance_to(portal.p) < float(link.self.half):
					linked_room = link.peer.room
					break
			var sealed: bool = config == floor_data["retired_door"] and linked_room.is_empty()
			if config == floor_data["retired_door"] and not linked_room.is_empty():
				var pose := _campus_pose(floor_data, (portal.p as Vector2) + normal * .5, normal.angle())
				check(campus.space.resume_pose(spec.room, pose) == pose,
					"a valid save on the shared dormitory threshold retains its exact pose")
				check(CampusData.rules().crossing(spec.room, pose).get("world") == linked_room,
					"the former street opening now enters its connected dormitory passage")
			check(solid == sealed and facade_hit == sealed, "scene %s edge %s agrees across facade and collision" % [spec["room"], config["edge"]])
	campus.select("teach1")
	var frame := hall.global_transform
	await _frames(2)
	# Force the loading overlap and test the actual outdoor triangles from both sides.
	facade.show()
	await _check_north_colonnade(hall, outside)
	tower.show()
	var body := hall.get_world_3d().direct_space_state
	campus.prepare(shaft.scene_id)
	var stair_model := shaft.get_node("Model") as Node3D
	stair_model.show()
	var across_walkway := shaft.to_global(Vector3(-5.3, 1.08, -2.2))
	var across_flight := shaft.to_global(Vector3(-5.3, 1.08, -1.3))
	check(not _mesh_hit(stair_model, across_walkway, across_flight)
		and not _mesh_hit(stair_model, across_flight, across_walkway),
		"east teaching stair concrete stays within the shaft at the gallery")
	for height: float in [.45, 1.58]:
		var paths := [[Vector3(23.6, height, 8.45), Vector3(27, height, 8.45)],
			[Vector3(24.5, height, 8.5), Vector3(24.5, height, 12.2)]]
		for path: Array in paths:
			var a: Vector3 = frame * path[0]
			var b: Vector3 = frame * path[1]
			check(not _mesh_hit(outside, a, b) and not _mesh_hit(outside, b, a), "outdoor models leave the drinking fountain corridor and west stairs clear at %s m" % height)
			check(body.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1)).is_empty(), "no invisible collider across the same passage")
	for stair: Dictionary in campus.space.campus.stair_layout:
		var transform := campus.space.frame(stair.id)
		var proxy: Node3D = outside.shells[stair.id]
		var levels: Array = stair.rooms
		proxy.show()
		for level in levels.size():
			var floor_proxy := outside.shells.get(levels[level]) as Node3D
			if floor_proxy != null: floor_proxy.show()
			for h: float in [.45, 1.58]:
				for x: float in [-.55, 0.0, .55]:
					var a := transform * Vector3(x, level * float(stair.rise) + h, -4.15)
					var b := transform * Vector3(x, level * float(stair.rise) + h, -1.0)
					var clear := not _mesh_hit(outside, a, b) and not _mesh_hit(outside, b, a)
					check(clear, "exterior shell and trim leave the stair entrance open at %s / %s (x %.2f, h %.2f)" % [stair.id, levels[level], x, h])
	campus.select(shaft.scene_id)
	campus.update_view(shaft.to_global(Vector3(0, .05, CampusPortals.THRESHOLD_Z)))
	check(tower.visible, "the stair exterior stays with the building when entering a shaft")
	var door: Dictionary = hall.layout.doors[0]
	for opened: bool in [false, true, false]:
		hall.set_door_open(door.key, opened)
		await _frames(2)
		for pose: bool in [false, true]:
			var rect := CampusGeometry.door_leaf_rect(door, pose)
			var middle := rect.get_center()
			var side := Vector3.RIGHT if pose else Vector3.BACK
			var a: Vector3 = frame * (Vector3(middle.x, 1.0, middle.y) - side * .12)
			var b: Vector3 = frame * (Vector3(middle.x, 1.0, middle.y) + side * .12)
			var leaves: Dictionary = hall._door_leaves[door.key]
			var mesh: Node3D = leaves["open" if pose else "closed"]
			var solid := not body.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1)).is_empty()
			check(solid == (pose == opened) and _mesh_hit(mesh, a, b) == solid, "rendered door panel and physical panel agree for %s / %s" % [opened, pose])
	campus.queue_free()
	await _frames(2)
	CampusData.tier = original_tier


## The home classroom opens toward the plaza. Check the actual indoor mesh, the
## outdoor mesh and the player's capsule, including both sides of the entrance.
func _check_north_colonnade(hall: CampusWorld, outside: CampusWorld) -> void:
	var rules := CampusData.make_module()
	var body := hall.get_world_3d().direct_space_state
	var player: PlayerController = preload("res://game/presentation/actors/player.tscn").instantiate()
	root.add_child(player)
	player.set_physics_process(false)
	for pair: Array in [[46, 45], [54, 52]]:
		var col := int(pair[0])
		var key := CampusGeometry.door_key(hall.layout, col, 15)
		hall.set_door_open(key, true)
		await _frames(2)
		var doorway := CampusGeometry.to_scene(hall.layout, CampusGeometry.tile_center(hall.layout, col, 15))
		var bay := CampusGeometry.to_scene(hall.layout, CampusGeometry.tile_center(hall.layout, pair[1], 21))
		var along := (bay - doorway).normalized()
		var room_side := doorway - along * 0.9
		var from := hall.to_global(Vector3(room_side.x, 1.58, room_side.y))
		var beyond := bay + 1.2 * along
		var to := hall.to_global(Vector3(beyond.x, 1.58, beyond.y))
		check(to.z < from.z, "leaving the home classroom faces campus north")
		for shot: Array in [[from, to], [to, from]]:
			check(not _mesh_hit(hall, shot[0], shot[1]) and not _mesh_hit(outside, shot[0], shot[1]),
				"the open classroom doorway sees through the colonnade from both sides at column %d" % col)
		hall.set_door_open(key, false)
	for col: int in [45, 47, 49, 51, 52]:
		var tile := CampusGeometry.to_scene(hall.layout, CampusGeometry.tile_center(hall.layout, col, 21))
		var inner := hall.to_global(Vector3(tile.x, 1.58, tile.y - 0.85))
		var outer := hall.to_global(Vector3(tile.x, 1.58, tile.y + 1.3))
		var pillar := col in [47, 51]
		var ray := PhysicsRayQueryParameters3D.create(inner, outer, 1)
		ray.exclude = [player.get_rid()]
		check(body.intersect_ray(ray).is_empty() != pillar, "only the colonnade piers block sight at column %d" % col)
		if pillar:
			check(_mesh_hit(hall, inner, outer) or _mesh_hit(outside, inner, outer), "each solid pier has a visible face")
		for path: Array in [[inner, outer], [outer, inner]]:
			var start: Vector3 = path[0] - Vector3.UP * 1.4
			var finish: Vector3 = path[1] - Vector3.UP * 1.4
			player.global_position = start
			var collision := player.move_and_collide(finish - start)
			check((collision != null) == pillar, "the player capsule crosses bays and stops at piers in both directions at column %d" % col)
			if pillar: continue
			var outward: bool = path[0] == inner
			var pose := player.capture_pose()
			if outward: pose = CampusSpace.transform_pose(hall.global_transform.affine_inverse(), pose)
			var crossing := rules.crossing("teach1" if outward else "out", pose)
			check(crossing.get("world") == ("out" if outward else "teach1"),
				"walking the bay selects the connected playable region at column %d" % col)
	player.queue_free()
	await _frames(2)


func _mesh_hit(node: Node3D, from: Vector3, to: Vector3) -> bool:
	for child: GeometryInstance3D in node.find_children("*", "GeometryInstance3D", true, false):
		if not child.is_visible_in_tree(): continue
		if child is MeshInstance3D:
			if _mesh_segment(child.mesh, child.global_transform, from, to): return true
		elif child is MultiMeshInstance3D:
			for i in child.multimesh.instance_count:
				if _mesh_segment(child.multimesh.mesh, child.global_transform * CampusPreview.instance_transform(child, i), from, to): return true
	return false


func _mesh_segment(mesh: Mesh, transform: Transform3D, from: Vector3, to: Vector3) -> bool:
	if mesh == null or is_zero_approx(transform.basis.determinant()): return false
	var inv := transform.affine_inverse()
	var a := inv * from
	var b := inv * to
	if mesh.get_aabb().grow(.001).intersects_segment(a, b) == null: return false
	var triangles := mesh.generate_triangle_mesh()
	return triangles != null and not triangles.intersect_segment(a, b).is_empty()
