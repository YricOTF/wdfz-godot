extends "res://tests/support/test_suite.gd"


class SeedProbe extends CampusWorld:
	var reused: Mesh

	func prepare_geometry() -> void:
		var seed := get_node_or_null("VisualSeeds/out") as MeshInstance3D
		if seed != null:
			reused = seed.mesh
		geometry_ready = true


func test_queue_and_late_seeds() -> void:
	var stream := CampusStream.new()
	var owner := CampusWorld.new()
	var outside := Node3D.new()
	var upstairs := Node3D.new()
	owner.add_child(outside)
	owner.add_child(upstairs)
	stream.request_preview(owner, outside, "out", Plane())
	var first := SeedProbe.new()
	first.scene_id = "teach2"
	stream.prepare(first)
	stream.request_preview(owner, upstairs, "teach3", Plane())
	var next := SeedProbe.new()
	next.scene_id = "teach3"
	stream.prepare(next)
	check(stream._queue.map(func(job: Dictionary) -> String: return job["id"]) == ["teach2", "teach3", "out", "teach3"],
		"later upstairs previews cannot overtake an already queued landing")
	stream.clear()
	check(not outside.has_meta("stream_pending") and not upstairs.has_meta("stream_pending"), "clearing reordered work releases every preview ticket")
	owner.free()
	# The campus is still being built when the floor is requested, then becomes
	# resident before dispatch. A detached copy must share its processed mesh.
	var landing := SeedProbe.new()
	landing.scene_id = "teach2"
	stream.prepare(landing)
	var campus := CampusWorld.new()
	campus.scene_id = "out"
	var model := MeshInstance3D.new()
	model.name = "Model"
	model.mesh = BoxMesh.new()
	campus.add_child(model)
	stream.keep(campus)
	var mesh := model.mesh
	var until := Time.get_ticks_msec() + 10000
	while not stream.has("teach2") and Time.get_ticks_msec() < until:
		stream.poll()
		await _frames(1)
	check(stream.has("teach2") and landing.reused == mesh, "queued floor reuses a neighbour that completed after it was requested")
	check(landing.get_node_or_null("VisualSeeds/out") != model and model.get_parent() == campus,
		"late seeding copies the detached tree without stealing the resident model")
	stream.clear()


func test_mesh_loading_backend() -> void:
	var resident := CampusResident.new()
	resident.space = CampusSpace.new(CampusData.rooms(), CampusData.layout("out"), CampusData.campus())
	root.add_child(resident)
	var previous_tier := CampusData.tier
	CampusData.tier = 0
	var has_renderer := DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() != "dummy"
	var previews := CampusStream.new()
	check(previews.main_thread_geometry == (not has_renderer or OS.get_name() == "Android"),
		"standalone portal previews use the same renderer ownership rule")
	for id: String in ["out", "lab1"]:
		# Cover the desktop exterior prefetch and the Android room reader.
		resident.mobile_streaming = id == "lab1"
		var region := resident.prepare(id, false)
		var floor_body := region.get_node("Collision")
		resident.warm_entry_models(PackedStringArray([id]))
		resident._start_model(id)
		check((resident._worker != null) == has_renderer and not region.geometry_ready,
			"the renderer determines whether the cold scene is read asynchronously: " + id)
		var deadline := Time.get_ticks_msec() + 30000
		while resident.entry_models_left() > 0 and Time.get_ticks_msec() < deadline:
			await _frames(1)
		check(region.geometry_ready and region.visual_tier == 0 and region.get_node("Collision") == floor_body,
			"raw or baked geometry installs on the original collision body: " + id)
		check(resident.last_visual_costs.has("mount") and resident.last_visual_costs.has("clip"), "mount and clipping are timed separately")
	var partial := resident.prepare("admin2", false)
	var body := partial.get_node("Collision")
	resident.warm_entry_models(PackedStringArray(["admin2"]))
	resident._start_model("admin2")
	var end := Time.get_ticks_msec() + 30000
	while resident._candidate == null and Time.get_ticks_msec() < end: await _frames(1)
	check(resident._candidate != null and not partial.geometry_ready, "instantiation yields before publishing")
	resident.cancel_entry_models()
	check(resident._candidate == null and resident._staging == null and not partial.has_node("Model") and partial.get_node("Collision") == body, "cancelling a detached candidate keeps physics")
	resident.warm_entry_models(PackedStringArray(["admin2"]))
	resident._start_model("admin2")
	CampusData.tier = 1
	while resident.entry_models_left() > 0 and Time.get_ticks_msec() < end: await _frames(1)
	check(partial.geometry_ready and partial.visual_tier == 1 and partial.get_node("Collision") == body and resident.cancelled_requests >= 2, "a stale tier cannot replace the requested model")
	var by_size := {}
	var reused := 0
	for node: CollisionShape3D in body.get_children():
		var box := node.shape as BoxShape3D
		if box == null: continue
		if by_size.get(box.size) == box: reused += 1
		by_size[box.size] = box
	check(reused > 0, "static colliders share immutable shapes without merging state")
	await _check_opening_worker(resident)
	_check_sliced_surfaces()
	for tier in CampusData.MODEL_TIERS:
		var garage := CampusData.instantiate_model("garage1", tier)
		var slots := CampusArchitecture.SURFACE_SLOTS
		if tier == CampusData.DEFAULT_TIER:
			# A mobile render comparison found one wheel pixel changed by
			# reimporting this tier. Keep the reference import and runtime fit.
			check(not garage.has_meta(slots.PREPARED), "the reference garage keeps its original import")
			garage = CampusArchitecture.refit(garage, "garage1")
		check(int(garage.get_meta(slots.PREPARED, -1)) == slots.SLOT_VERSION,
			"garage materials ready at tier %d" % tier)
		garage.free()
	CampusData.tier = 0
	await _check_crossing_priority(resident)
	await _check_approach(resident)
	resident.free()
	CampusData.tier = previous_tier


func _check_crossing_priority(school: CampusResident) -> void:
	# The first draw outside can still see a previous neighbour. A second
	# crossing before the next draw must take the only reader for itself.
	var room := school.prepare("admin1", false)
	var body := room.get_node("Collision")
	var other := school.prepare("teach2", false)
	school.select("lab1", true)
	school.select("out", true)
	school._wanted = PackedStringArray(["out", "teach2"])
	school._process(0.0)
	check(school._staging == null, "crossing the threshold does not dispatch a stale neighbour")
	school.select("admin1", true)
	if CampusStream.uses_dummy_renderer(): school._process(0.0)
	check(school.has_pending_model("admin1") and not room.geometry_ready,
		"a cold destination starts before speculative neighbours or eviction")
	var cancellations := school.cancelled_requests
	school.select("teach2", true)
	check(school._staging != null and school._staging.scene_id == "admin1",
		"a rapid turn does not start a second concurrent scene reader")
	var until := Time.get_ticks_msec() + 20000
	while school.cancelled_requests == cancellations and Time.get_ticks_msec() < until: await _frames(1)
	check(school.has_pending_model("teach2") and not room.geometry_ready and room.get_node("Collision") == body,
		"obsolete work is discarded and its slot reused in the same tick")
	while not other.geometry_ready and Time.get_ticks_msec() < until: await _frames(1)
	check(other.geometry_ready and school.active == "teach2" and not room.has_node("Model"),
		"only the last direction installs a visual")
	school.suspend()


func _check_approach(school: CampusResident) -> void:
	var door := {}
	for portal: Dictionary in school._portals:
		if portal.a == "out" and portal.b == "admin1":
			door = portal
			break
	check(not door.is_empty(), "the administrative building has an exterior threshold")
	if door.is_empty(): return
	var world: CampusWorld = school.regions.admin1
	var collision := world.get_node("Collision")
	CampusData.tier = 2
	school.select("out", true)
	var yard: CampusWorld = school.regions.out
	var previous := yard.visual_tier
	# The outdoor model is already present. Isolate the two indoor loading passes.
	yard.visual_tier = CampusData.tier
	for distance: float in [54.0, 24.0, 5.0, 54.0]:
		school.update_view(door.at - door.toward_b * distance)
		var expected := 0 if distance == 54.0 and world.visual_tier != 2 else 2
		check(school._wanted.has("admin1") and school._detail_count() <= CampusResident.MOBILE_DETAIL_LIMIT, "bounded approach work")
		var deadline := Time.get_ticks_msec() + 20000
		while not school._current(world) and Time.get_ticks_msec() < deadline: await _frames(1)
		check(world.visual_tier == expected and world.get_node("Collision") == collision,
			"entrance preview, promotion and retreat preserve collision at %d m" % int(distance))
	school.select("admin1", true)
	check(school.waiting_region().is_empty() and not school.has_pending_model("admin1"), "walk-in needs no new active ticket")
	school.trim_memory(true)
	check(school._previews.is_empty() and school._current(world), "memory pressure releases speculative work, not the active room")
	yard.visual_tier = previous
	school.suspend()


func _check_sliced_surfaces() -> void:
	var model := Node3D.new()
	var node := MeshInstance3D.new()
	var source := ArrayMesh.new()
	var material := StandardMaterial3D.new()
	for n in 3:
		source.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
		source.surface_set_material(n, material)
	node.mesh = source
	model.add_child(node)
	var cut := AABB(Vector3(-.25, -.25, -.7), Vector3(.5, .5, 1.4))
	var work := CampusShell.start_openings(model, [cut])
	# An expired deadline always makes one unit of progress, even on slow devices.
	check(not work.apply(model, 0) and work.reading and work.parts[0][0].size() == 1,
		"readback yields after one surface and leaves the source unchanged")
	work.join()
	check(node.mesh == source and not work.busy(), "cancellation during readback has no worker to reap")
	work = CampusShell.start_openings(model, [cut])
	while work.reading: work.apply(model, 0)
	work.join()
	if work.slot == 0: work.apply(model, 0)
	check(work.slot == 1 and node.mesh == source, "a partial upload never replaces a mesh")
	while not work.apply(model, 0): pass
	check(node.mesh != source and node.mesh.get_surface_count() == 3 and node.mesh.surface_get_material(2) == material,
		"all clipped surfaces and their materials commit together")
	model.free()


func _check_opening_worker(resident: CampusResident) -> void:
	for id: String in ["teach1", "admin1", "lab2", "teach3", "lab3", "teach4", "lab4"]:
		var world := resident._make(id)
		world.layout = CampusData.layout(id)
		var original := CampusData.instantiate_model(id, 0)
		var staged := CampusData.instantiate_model(id, 0)
		for phase: String in ["refit", "instances", "clip", "landings"]:
			original = world.advance_visual(original, 0, phase)
			var work: CampusShell.OpeningWork
			if phase in ["clip", "landings"]: work = world.start_openings(staged, phase)
			if work != null:
				var deadline := Time.get_ticks_msec() + 20000
				while not work.apply(staged, Time.get_ticks_usec() + 1):
					if Time.get_ticks_msec() > deadline:
						work.join()
						check(false, "opening worker timed out")
						break
					await _frames(1)
			staged = world.advance_visual(staged, 0, phase, work != null)
		var a := original.find_children("*", "MeshInstance3D", true, false)
		var b := staged.find_children("*", "MeshInstance3D", true, false)
		var same := a.size() == b.size()
		for n in mini(a.size(), b.size()):
			var old: Mesh = a[n].mesh
			var current: Mesh = b[n].mesh
			if old == current: continue
			if old == null or current == null or old.get_surface_count() != current.get_surface_count():
				same = false
				break
			for slot in old.get_surface_count():
				if old.surface_get_arrays(slot) != current.surface_get_arrays(slot): same = false
		check(same, id + " staged opening surfaces match the synchronous preview")
		original.free()
		staged.free()
		world.free()


## The exporter folds small furniture batches into static geometry on lower tiers.
## Every table still needs exactly one replacement at its playable tile.
func test_campus_fittings() -> void:
	for tier in [0, 2, 3]:
		var canteen := CampusArchitecture.refit(CampusData.instantiate_model("canteen1", tier), "canteen1")
		var dining := canteen.find_child("CanteenTable", true, false) as MultiMeshInstance3D
		check(dining != null and dining.multimesh.instance_count == 90, "all dining tables have benches at tier %d" % tier)
		if dining != null:
			var room := CampusData.layout("canteen1")
			var tiles := {}
			for i in dining.multimesh.instance_count:
				var p := CampusPreview.instance_transform(dining, i).origin
				tiles[CampusGeometry.to_world(room,p.x,p.z)] = true
			for r in int(room.rows):
				for c in int(room.cols):
					if String(room.grid[r]).substr(c,1) == "t":
						check(tiles.has(CampusGeometry.tile_center(room,c,r)), "dining table shares its gameplay footprint")
		canteen.free()
	var classroom := CampusArchitecture.refit(CampusData.instantiate_model("teach1", 0), "teach1")
	var desks := classroom.find_child("Desk", true, false) as MultiMeshInstance3D
	var seat: Dictionary = CampusData.layout("teach1").seats[0].seated
	var chair := Vector3(seat.scene_x, 0, seat.scene_z)
	var desk_center := chair - Vector3(.4 + CampusArchitecture.DESK_SETBACK, 0, 0)
	var nearest := CampusPreview.instance_transform(desks, 0)
	for i in desks.multimesh.instance_count:
		var desk := CampusPreview.instance_transform(desks, i)
		if desk.origin.distance_squared_to(desk_center) < nearest.origin.distance_squared_to(desk_center): nearest = desk
	var desk_faces := desks.multimesh.mesh.generate_triangle_mesh()
	var sleeve := nearest.affine_inverse() * (chair + Vector3(-.265, .77, .13))
	var knee := nearest.affine_inverse() * (chair + Vector3(-.38, .60, .10))
	var book := nearest.affine_inverse() * (chair + Vector3(-.56, .82, 0))
	check(desk_faces.intersect_segment(sleeve, sleeve - Vector3.UP * .075).is_empty(), "a seated sleeve clears the near edge of the actual desktop")
	check(desk_faces.intersect_segment(knee, knee - Vector3.UP * .20).is_empty(), "the fitted book shelf leaves space for the knees")
	check(not desk_faces.intersect_segment(book, book - Vector3.UP * .09).is_empty(), "the writing surface remains under the desk card")
	var under := Vector3(0, .69, .12)
	check(not desk_faces.intersect_segment(under, under + Vector3.UP * .055).is_empty(), "the tabletop has a closed underside on the seated side")
	SceneMaterials.apply(classroom, 0)
	var desk_mesh := desks.multimesh.mesh
	for surface in desk_mesh.get_surface_count():
		var finish := desk_mesh.surface_get_material(surface) as StandardMaterial3D
		check(finish != null and finish.albedo_texture != null, "the classroom desk underside, edging and supports use textured finishes")
	root.add_child(classroom)
	var floor_point := nearest.origin + Vector3(.14, 0, 0)
	var geometry := preload("res://tests/suites/geometry.gd").new(_runner)
	check(not geometry._mesh_hit(classroom, floor_point + Vector3.UP * .012, floor_point + Vector3.UP * .001),
		"no obsolete rectangles cover the floor texture below the fitted desk")
	check(geometry._mesh_hit(classroom, floor_point + Vector3.UP * .012, floor_point - Vector3.UP * .012),
		"the tiled floor remains under the desk")
	classroom.free()
	for link: String in ["link2", "link2_3", "link2_4"]:
		var bridge := CampusWorld.build_visual(link, 0)
		var frames := bridge.find_children("Cell_Frame_*", "MeshInstance3D", true, false)
		var intact := bridge.find_child("Frame", true, false) as MeshInstance3D
		if intact != null: frames.append(intact)
		check(not frames.is_empty(), "the orange walkway uses the structural model in previews: " + link)
		var clear := true
		var covered := false
		for frame: MeshInstance3D in frames:
			var local := CampusShell._transform(frame, bridge).affine_inverse()
			var faces := frame.mesh.generate_triangle_mesh()
			clear = clear and faces.intersect_segment(local * Vector3(0, 1.65, -11.9), local * Vector3(0, 1.65, 11.9)).is_empty()
			covered = covered or not faces.intersect_segment(local * Vector3(0, 4.3, 4.5), local * Vector3(0, 3.4, 4.5)).is_empty()
		check(clear, "the truss leaves the crossing clear: " + link)
		check(covered == (link == "link2_4"), "only the highest orange walkway carries the pitched roof: " + link)
		bridge.free()

func test_admin_offices() -> void:
	for floor_number in range(1, 6):
		var room := CampusData.layout("admin%d" % floor_number)
		var grid := "".join(room.grid)
		check(grid.count("d") >= 6 and grid.count("d") < 20 and grid.count("R") >= 4,
			"%s has office desks and file shelves" % room.id)
		check(room.boxes.any(func(b: Dictionary) -> bool:
			return b.k == "furniture" and float(b.y1) >= .75 and float(b.y1) <= .80 \
				and maxf(float(b.x1) - float(b.x0), float(b.z1) - float(b.z0)) >= 1.8),
			"%s has a desk-height collision at adult workstation width" % room.id)
		# Every floor has a north-wall computer. Floors 2–5 also have one in a staff island.
		var screens: Array = room.boxes.filter(func(b: Dictionary) -> bool:
			return b.k == "furniture" and float(b.y0) > .9 and float(b.y1) > 1.25 \
				and is_equal_approx(float(b.x1) - float(b.x0), .53) and is_equal_approx(float(b.z1) - float(b.z0), .055))
		check(screens.size() == (1 if floor_number == 1 else 2),
			"%s keeps the planned number of staff-room computers" % room.id)
	var registry := CampusData.layout("admin3")
	var at := CampusGeometry.to_scene(registry, CampusGeometry.tile_center(registry, 30, 3))
	var lending := CampusGeometry.to_scene(registry, CampusGeometry.tile_center(registry, 8, 2))
	var samples := {"torn page": Vector3(at.x+.22, .80, at.y+.30), "lending card": Vector3(lending.x, .816, lending.y)}
	for tier in [0, 3]:
		var model := CampusData.instantiate_model("admin3", tier)
		for name: String in samples:
			var above: Vector3 = samples[name]
			var has_top := false
			for mesh: MeshInstance3D in model.find_children("admin3_m*", "MeshInstance3D", true, false):
				if not mesh.get_aabb().grow(.04).has_point(above): continue
				if not mesh.mesh.generate_triangle_mesh().intersect_segment(above, above - Vector3.UP*.03).is_empty():
					has_top = true
					break
			check(has_top, "%s has a supporting surface in model tier %d" % [name, tier])
		model.free()
	check(String(CampusData.layout("admin1").grid[2])[46] == "f" and String(CampusData.layout("admin5").grid[2])[6] == "f",
		"the two archive interactions keep their file cabinets")
	check(String(CampusData.layout("admin2").grid[3])[5] == "K" and String(registry.grid[20])[27] == "D",
		"the radio console and data terminal remain in their marked locations")
	check("".join(CampusData.layout("lab3").grid).count("n") > 20, "the laboratory retains its computer rows")



func test_connections() -> void:
	for door: Dictionary in CampusData.campus()["campus_doors"]["doors"]:
		var id := String(door["room"])
		var room := CampusData.layout(id)
		var p: Vector2 = CampusGeometry.door_port(room, door)["p"]
		var inside := CampusGeometry.to_scene(room, p)
		var outside := CampusGeometry.campus_frame(room) * Vector3(inside.x, 0, inside.y)
		check(CampusConnections.nearby("out", outside).has(id), "approaching %s prepares the correct building" % id)
		check(CampusConnections.nearby(id, Vector3(inside.x, 0, inside.y)).has("out"), "%s prepares the campus before its exit" % id)
	for stair: Dictionary in CampusData.campus()["stair_layout"]:
		for level in (stair["rooms"] as Array).size():
			var ids := CampusConnections.nearby(String(stair["id"]), Vector3(0, level * float(stair["rise"]), 0))
			check(ids.has(String(stair["rooms"][level])) and ids.size() <= 2, "%s level %d warms its landing without loading the whole building" % [stair["id"], level])
	var cfg: Dictionary = CampusData.campus().campus_link
	for passage: String in CampusSpace.BRIDGES + CampusSpace.DORM_PASSAGES:
		for link: Dictionary in CampusPortals.link_ports(cfg, CampusData.rooms(), passage):
			var local := CampusGeometry.to_scene(CampusData.layout(passage), link.self.p)
			var neighbours := CampusConnections.nearby(passage, Vector3(local.x, 0, local.y))
			check(neighbours.has(link.peer.room), "approaching the passage threshold prepares " + link.peer.room)
	check(CampusConnections.nearby("missing", Vector3.ZERO).is_empty(), "unregistered space cannot request arbitrary assets")


func _check_exterior_lights() -> void:
	var model := Node3D.new()
	var lights := CampusLighting.new()
	for i in 3:
		var node := MeshInstance3D.new()
		node.name = "Window%d" % i
		node.mesh = BoxMesh.new()
		var material := StandardMaterial3D.new()
		material.resource_name = "wdfz_live:lit" if i < 2 else "static"
		node.mesh.surface_set_material(0, material)
		model.add_child(node)
	lights._collect_live(model)
	var expected := lights.live_mats.duplicate(true)
	CampusLighting.index_exterior(model)
	var index: Dictionary = model.get_meta(CampusLighting.LIVE_INDEX)
	check(index.paths.size() == 2 and lights.live_count() == 2, "distinct live materials sharing a name keep their own bindings")
	lights._collect_live(model)
	check(lights.live_mats == expected, "indexed light binding preserves the original material references")
	index.paths.pop_back()
	lights._collect_live(model)
	check(lights.live_mats == expected, "an incomplete light index falls back to a full scan")
	index.paths.append(NodePath("Missing"))
	lights._collect_live(model)
	check(lights.live_mats == expected, "a missing indexed mesh cannot suppress window lights")
	model.free()
	lights.free()


func test_daylight() -> void:
	_check_exterior_lights()
	var previous_mobile := CampusLighting.mobile_renderer
	CampusLighting.mobile_renderer = RenderingServer.get_current_rendering_method() == "mobile"
	var outside := CampusLighting.new()
	root.add_child(outside)
	outside.setup("out", null, null, 0)
	for id: String in ["teach1", "teach2", "admin1", "lab1", "dorm1", "canteen1", "stair_teach_w"]:
		var room := CampusLighting.new()
		root.add_child(room)
		room.setup(id, CampusData.layout(id), null, 0)
		for minutes: float in [360, 720, 1080, 1140, 1380]:
			outside.update(0, minutes, null)
			room.update(0, minutes, null)
			check(is_equal_approx(room.env.ambient_light_energy, outside.env.ambient_light_energy)
				and room.env.ambient_light_color.is_equal_approx(outside.env.ambient_light_color)
				and is_equal_approx(room.sun_light.light_energy, outside.sun_light.light_energy)
				and room.sun_light.basis.is_equal_approx(outside.sun_light.basis), "%s and outdoors share sky/sun at %d" % [id, minutes])
			check(is_equal_approx(room.env.fog_density, outside.env.fog_density) and is_equal_approx(room.post_exposure, outside.post_exposure), "crossing %s does not jump fog/exposure at %d" % [id, minutes])
		room.update(0, 720, null)
		var daylight := room.env.ambient_light_energy
		var fill := room.cam_light.light_energy
		room.update(0, 1380, null)
		check(room.env.ambient_light_energy < daylight * .1 and room.cam_light.light_energy < fill * .15, "%s becomes dark at night, including the camera fill" % id)
		room.update(0, 720, null)
		room.blackout = true
		room.update(0, 720, null)
		if not room._open_air():
			check(room.env.ambient_light_energy < daylight * .2 and room.room_lights.all(func(l: OmniLight3D) -> bool: return is_zero_approx(l.light_energy)), "blackout still extinguishes %s" % id)
		room.free()
	var garage := CampusLighting.new()
	root.add_child(garage)
	garage.setup("garage1", CampusData.layout("garage1"), null, 0)
	outside.update(0, 720, null)
	garage.update(0, 720, null)
	check(garage.env.ambient_light_energy < outside.env.ambient_light_energy * .2, "underground garage retains its intentional darkness")
	garage.free()
	outside.free()
	CampusLighting.mobile_renderer = previous_mobile


func test_residency(quality: int = -1) -> void:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir() + "/streaming/save.json")
	app.settings = GameSettings.new(_test_path.get_base_dir() + "/streaming/settings.json")
	root.add_child(app)
	await _frames(2)
	if quality >= 0:
		app._setting_changed("quality", quality)
	app.router.continuous_campus = false
	app.router.stream.allow_headless = true
	app.start_new_game()
	print("STREAM: starting region built")
	app.set_physics_process(false)
	app.set_process(false)
	app.player.enabled = false
	if DisplayServer.get_name() != "headless":
		# The entry curtain stays up until the first campus frame is drawn.
		# Begin the player's walk after the same barrier as GameApp._load_then().
		await RenderingServer.frame_post_draw
	var first := app._campus_world()
	var mesh := first.get_node("Model")
	var collision := first.get_node("Collision")
	var old_fx := first.anomaly_fx
	var door: Dictionary = CampusData.campus()["campus_doors"]["doors"][0]
	var port := CampusGeometry.door_port(first.layout, door)
	app.school().seated = false
	app.player.seated = false
	app.player.place(_campus_pose(first.layout, (port["p"] as Vector2) + (port["n"] as Vector2) * 2.0, PI * .5))
	app.player.enabled = true
	app._campus_step(.016)
	check(app.session.world_id == "teach1" and app.router.stream.pending("out") and first.get_node("Model") == mesh,
		"a cold walking threshold queues preparation and keeps valid collision instead of synchronously switching")
	app.player.enabled = false
	app.router.prepare("out")
	var until := Time.get_ticks_msec() + 180000
	while not app.router.warm("out") and Time.get_ticks_msec() < until:
		await _frames(1)
	check(app.router.warm("out"), "outdoor geometry is ready before crossing")
	print("STREAM: outdoor region ready")
	var prepared: CampusWorld = app.router.stream.cached.get("out")
	if prepared == null:
		app.queue_free()
		await _frames(2)
		return
	var outdoor_model := prepared.get_node("Model")
	check(not prepared.is_inside_tree() and prepared.lighting == null and prepared.anomaly_fx == null, "prefetch has no active collision, light environment or anomaly adapters")
	Input.action_press("move_forward")
	app.player.enabled = true
	app.player.set_touch_move(Vector2(0, -1))
	app.player.set_touch_sprint(true)
	app.player.velocity = Vector3(0, 0, -3)
	var source_yaw := app.player.rotation.y
	var pose := {"position": [100.0, 0.05, 220.0], "yaw": source_yaw + PI / 2, "pitch": .2}
	var switched_at := Time.get_ticks_usec()
	app.travel("out", pose, true)
	print("STREAM: prepared exit took ", (Time.get_ticks_usec() - switched_at) / 1000.0, " ms")
	check(app._campus_world().get_node("Model") == outdoor_model and app.router.stream.hits > 0, "crossing adopts the already built model without loading it again")
	check(Input.is_action_pressed("move_forward") and app.player.velocity.distance_to(Vector3(-3, 0, 0)) < .001, "seamless crossing preserves held input and rebases momentum")
	check(app.player._touch_move == Vector2(0, -1) and app.player._touch_sprint, "crossing keeps the held touch stick and sprint toggle")
	Input.action_release("move_forward")
	app.player.enabled = false
	app.player.clear_input()
	check(app.router.stream.cached.has("teach1") and not (app.router.stream.cached["teach1"] as Node).is_inside_tree(), "the building stays resident with its physics removed from the live world")
	check(app._campus_world().door_previews[0].get_child_count() > 0, "the view back through the entry is ready before crossing")
	var preview := app._campus_world().door_previews[3]
	var threshold: Vector2 = preview.get_meta("door_threshold")
	app._campus_world().set_player_scene(Vector3(threshold.x, 0, threshold.y))
	check(preview.get_child_count() == 0 and preview.get_meta("stream_pending", false), "approaching a door queues its view without synchronously loading or clipping geometry")
	until = Time.get_ticks_msec() + 180000
	while preview.get_child_count() == 0 and Time.get_ticks_msec() < until:
		await _frames(1)
	check(preview.get_child_count() > 0, "the worker installs the connected interior view")
	await _frames(2)
	check(not is_instance_valid(old_fx), "leaving discards old anomaly presentation instead of caching it")
	app.campus().restore({"open_doors": ["teach1:10:15"]})
	app.school().tsec = 1380
	app.travel("teach1", CampusData.rules().start_pose(), true)
	check(second_light_is_night(app), "the first frame after a night-time crossing already has night lighting")
	await _frames(2)
	var second := app._campus_world()
	check(second.get_node("Model") == mesh and second.get_node("Collision") == collision, "returning through the door reuses the original mesh and collision objects")
	check(second._door_bodies["teach1:10:15"].disabled, "reactivation synchronizes current door rules with retained collision")
	check(app.router.get_child_count() == 1, "only the current region contributes physics and an environment")
	var active := app.router.world_instance()
	check(app.router.switch_to("not_registered") != "" and app.router.world_instance() == active, "invalid destinations leave the current world and cache untouched")
	for id: String in ["guard1", "gear1", "trash1", "bell1"]:
		app.travel(id, CampusData.rules().default_spawn(id), false)
		check(app.router.stream.cached.size() <= CampusStream.CACHE_LIMIT, "residency stays bounded after visiting %s" % id)
	app.router.prepare("lab1")
	app.return_to_menu()
	check(app.router.stream.cached.is_empty() and app.router.stream._queue.is_empty(), "returning to menu releases the complete residency cache")
	app.queue_free()
	await _frames(3)


func second_light_is_night(app: GameApp) -> bool:
	var light := app._campus_world().lighting
	return is_equal_approx(light.clock_minutes, 1380) and float(light.terms["day"]) < .01
