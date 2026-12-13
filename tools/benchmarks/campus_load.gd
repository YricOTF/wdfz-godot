extends SceneTree
## Start a separate process for each sample. New writes the dedicated save used by continue.
const APP := preload("res://game/app/app.tscn")
const SLOT := "user://campus-load-benchmark/slot.json"
## Both the original classroom spawn and the seated save preloaded these eight regions.
const DESK_REGIONS := ["lift_teach", "link1", "link2", "out", "stair_lab", "stair_teach_e", "teach1", "teach2"]
var app: GameApp
var started := 0
var previous_frame := 0
var worst_frame_ms := 0.0
var elapsed_frames := PackedFloat64Array()
var cpu_frames := PackedFloat64Array()
var gpu_frames := PackedFloat64Array()
var stages := {}
var last_costs := {}
var resource_log := ""
var watched := PackedStringArray()
var residency := []


## Poll the cache only. Loading assets here would invalidate the measurement.
func _watch(directory: String) -> void:
	for entry in ResourceLoader.list_directory(directory):
		if entry.ends_with("/"): _watch(directory + entry)
		else: watched.append(directory + entry)


func _record_residency(at: String) -> void:
	if resource_log.is_empty(): return
	var paths := PackedStringArray()
	for path in watched:
		if ResourceLoader.has_cached(path): paths.append(path.trim_prefix("res://"))
	residency.append({"at": at, "cached": paths})


func _stats(values: PackedFloat64Array) -> Dictionary:
	if values.is_empty(): return {}
	values.sort()
	var n := values.size()
	var slow := ceili(n * 0.01)
	var total := 0.0
	var overruns := 0
	for i in n:
		if values[i] > 33.0: overruns += 1
		if i >= n - slow: total += values[i]
	return {"samples": n, "p50": values[ceili(n * .50) - 1], "p95": values[ceili(n * .95) - 1],
		"p99": values[ceili(n * .99) - 1], "max": values[-1], "over_33_ms": overruns,
		"one_percent_low_fps": 1000.0 * slow / total if total > 0.0 else null}


func _initialize() -> void:
	call_deferred("_run")


func _frame() -> void:
	var now := Time.get_ticks_usec()
	var dt := (now - previous_frame) / 1000.0
	worst_frame_ms = maxf(worst_frame_ms, dt)
	previous_frame = now
	elapsed_frames.append(dt)
	if DisplayServer.get_name() != "headless":
		var rid := root.get_viewport_rid()
		var cpu := RenderingServer.viewport_get_measured_render_time_cpu(rid)
		var gpu := RenderingServer.viewport_get_measured_render_time_gpu(rid)
		if cpu > 0.0: cpu_frames.append(cpu)
		if gpu > 0.0: gpu_frames.append(gpu)
	if is_instance_valid(app.router.resident):
		var current: Variant = app.router.resident.get("last_visual_costs")
		if current is Dictionary and current.has("id") and not is_same(current, last_costs):
			stages[current.id] = current
			last_costs = current


func _elapsed() -> float:
	return (Time.get_ticks_usec() - started) / 1000.0


func _meshes(model: Node3D) -> int:
	if model == null: return 0
	var meshes := 0
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if node.mesh != null: meshes += 1
	for node: MultiMeshInstance3D in model.find_children("*", "MultiMeshInstance3D", true, false):
		if node.multimesh != null and node.multimesh.instance_count > 0: meshes += 1
	return meshes


func _shapes(world: CampusWorld) -> int:
	var collision := world.get_node_or_null("Collision") as StaticBody3D
	if collision == null or collision.collision_layer == 0: return 0
	var shapes := 0
	for owner_id in collision.get_shape_owners():
		if not collision.is_shape_owner_disabled(owner_id): shapes += collision.shape_owner_get_shape_count(owner_id)
	return shapes


func _model_counts() -> Dictionary:
	var world := app._campus_world()
	if world == null or not world.geometry_ready: return {}
	var model := world.get_node_or_null("Model") as Node3D
	if model == null or not model.is_visible_in_tree(): return {}
	var meshes := _meshes(model)
	var shapes := _shapes(world)
	return {"mesh_nodes": meshes, "collision_shapes": shapes} if meshes and shapes else {}


func _fail(reason: String) -> void:
	printerr("CAMPUS LOAD FAILED: ", reason)
	quit(1)


## Godot exposes cumulative pipeline counts, not compiler CPU time.
func _pipelines() -> Dictionary:
	if CampusStream.uses_dummy_renderer(): return {}
	return {"canvas": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS)),
		"mesh": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH)),
		"surface": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE)),
		"draw": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)),
		"specialization": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION))}


## Report the in-flight ticket. last_visual_costs may still refer to the previous room.
func _route_status(school: CampusResident, region: CampusWorld, collider: Node) -> Dictionary:
	var actual := app.session.world_id if app.session != null else ""
	var ticket := String(school._measure.get("id", "")) if school._staging != null else ""
	return {"world": actual, "active": school.active, "reading": school._worker != null and school._worker.is_alive(),
		"ticket": ticket, "phase": school._phase if not ticket.is_empty() else null,
		"ready": region.geometry_ready, "tier": region.visual_tier, "target_tier": CampusData.tier,
		"collision_intact": is_instance_valid(collider) and region.get_node_or_null("Collision") == collider,
		"has_model": region.has_node("Model"), "paused": paused}


## A deterministic adapter stress test, separate from the real doorway above.
## Use a fixed pose in each region. Avoid counting input or waiting for player movement.
func _route() -> Array:
	var itinerary := ["admin1", "stair_admin", "admin2", "lift_admin", "admin1", "out",
		"dorm1", "out", "stair_garage", "garage1", "stair_garage", "out", "teach1",
		"stair_teach_e", "teach2", "link2", "lab2", "stair_lab", "lab3", "stair_lab_e",
		"lab2", "link1", "admin2"]
	var results := []
	var school := app.router.resident
	for direction in ["outbound", "inbound"]:
		for id: String in itinerary:
			var origin := app.session.world_id
			if id == origin: continue
			var region: CampusWorld = school.regions[id]
			var collider := region.get_node("Collision")
			var cached := region.geometry_ready and region.visual_tier == CampusData.tier
			var pipelines := _pipelines()
			var before := Time.get_ticks_usec()
			var error := app.travel(id, app.campus().default_spawn(id), false, true)
			var switched := Time.get_ticks_usec()
			if not error.is_empty() or app.session.world_id != id or region.get_node_or_null("Collision") != collider:
				printerr("Route switch failed ", origin, " -> ", id, " ", error, " ", _route_status(school, region, collider))
				return []
			var times := PackedFloat64Array()
			var last := before
			var next_report := before + 5000000
			while true:
				await process_frame
				var now := Time.get_ticks_usec()
				times.append((now - last) / 1000.0)
				last = now
				# Include the final draw. A slow first presentation may complete the
				# model and exceed the budget in the very same frame.
				if now - before > 30000000:
					printerr("Route timeout ", direction, " ", origin, " -> ", id, " ms=", (now - before) / 1000.0,
						" switch_ms=", (switched - before) / 1000.0, " ", _stats(times), " ", _route_status(school, region, collider),
						" pipelines=", pipelines, " -> ", _pipelines(), " last_phases_usec=", school.last_visual_costs)
					return []
				if region.geometry_ready and region.visual_tier == CampusData.tier: break
				if now >= next_report:
					print("ROUTE WAIT ", direction, " ", origin, " -> ", id, " ms=", (now - before) / 1000.0,
						" frames=", times.size(), " switch_ms=", (switched - before) / 1000.0,
						" ", _route_status(school, region, collider), " pipelines=", pipelines, " -> ", _pipelines())
					next_report = now + 5000000
			if not region.has_node("Model") or region.get_node_or_null("Collision") != collider or school.active != id:
				printerr("Route lost model, collision or destination ", origin, " -> ", id, " ", _route_status(school, region, collider))
				return []
			_record_residency(id)
			var costs := school.last_visual_costs
			results.append({"direction": direction, "from": origin, "to": id, "cached": cached,
				"switch_ms": (switched - before) / 1000.0, "model_ms": (last - before) / 1000.0,
				"frames_ms": _stats(times), "pipelines_before": pipelines, "pipelines_after": _pipelines(),
				"phases_usec": costs if not cached and costs.get("id") == id else {}})
		itinerary.reverse()
	return results


func _finish_opening() -> void:
	# Finish the real opening without including player thinking time in the measurement.
	if app.exam_flow.panel_visible():
		for _step in 4: app.exam_flow.panel._submit.pressed.emit()
		if is_instance_valid(app._opening_cut): app._opening_cut.tick(OpeningCut.DUR_SHORT)
	if app.opening_busy():
		if app._opening_cut != null and app._opening_cut.on: app._opening_cut.end(true)
		else: app.ui._end_opening(true)


## Exercise the real pause/resume handlers, not a simulated OS process death.
## Run after the timed door crossing. Sample memory only after queued frees.
func _cycles(count: int, scenario: String) -> Array:
	var results := []
	for step in count:
		var school := app.router.resident
		var world := app._campus_world()
		var collision := world.get_node("Collision")
		var pose := app.player.capture_pose()
		app._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		if not paused or app.player.enabled: return []
		app._notification(Node.NOTIFICATION_OS_MEMORY_WARNING)
		app._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		await process_frame
		if not paused or not school._low_memory or not app.router.school_ready(): return []
		app.resume_game()
		if paused or not app.player.enabled or not is_instance_valid(collision): return []
		if world.get_node("Collision") != collision or app.player.capture_pose() != pose: return []
		app.return_to_menu()
		for frame in 3: await process_frame
		if is_instance_valid(school) or app.router.resident != null or app.session != null: return []
		var row := {"cycle": step + 1, "menu_nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			"menu_objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
			"menu_static": OS.get_static_memory_usage(), "orphan_nodes": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))}
		var start := Time.get_ticks_usec()
		if scenario == "new":
			app._start_at_desk("easy", "none", StudentCast.DEFAULT, false)
		else:
			app._continue_with_loading()
		var curtain := app.ui.loading_screen
		while app.starting(): await process_frame
		if is_instance_valid(curtain) and curtain.is_inside_tree(): await curtain.tree_exited
		if app.session == null or app.session.world_id != "teach1": return []
		_finish_opening()
		if not app.player.enabled or not app.router.school_ready() or _model_counts().is_empty(): return []
		row["reload_ms"] = (Time.get_ticks_usec() - start) / 1000.0
		row["play_static"] = OS.get_static_memory_usage()
		results.append(row)
	return results


func _run() -> void:
	var scenario := "new"
	var quality := 2
	var cycles := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--resource-log="): resource_log = arg.trim_prefix("--resource-log=")
		if arg.begins_with("--cycles="): cycles = arg.trim_prefix("--cycles=").to_int()
		if arg.begins_with("--case="): scenario = arg.trim_prefix("--case=")
		if arg.begins_with("--quality="): quality = arg.trim_prefix("--quality=").to_int()
	if scenario not in ["new", "continue"] or quality < 0 or quality > 4:
		_fail("expected --case=new|continue and --quality=0..4")
		return
	var headless := DisplayServer.get_name() == "headless"
	if not resource_log.is_empty():
		_watch("res://assets/")
		_watch("res://content/")
		watched.sort()
	app = APP.instantiate()
	app.saves = SaveStore.new(SLOT)
	app.settings = GameSettings.new(app.saves.side_path("settings.json"))
	root.add_child(app)
	await process_frame
	app._setting_changed("quality", quality)
	if not headless: await RenderingServer.frame_post_draw
	if scenario == "continue" and not app.saves.exists():
		_fail("run --case=new once in the same isolated user profile")
		return

	_record_residency("menu")
	var settings := app.settings.graphics().duplicate(true)
	print("CAMPUS LOAD START ", scenario, " quality=", quality)
	var report := {"scenario": scenario, "quality": quality, "graphics": settings,
		"engine": Engine.get_version_info().string, "display": DisplayServer.get_name(),
		"renderer": RenderingServer.get_current_rendering_method(), "driver": RenderingServer.get_current_rendering_driver_name(),
		"device": RenderingServer.get_video_adapter_name(), "resolution": [root.size.x, root.size.y],
		"render_scale": root.scaling_3d_scale, "model_tier": CampusData.tier}
	started = Time.get_ticks_usec()
	previous_frame = started
	if not headless: RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	process_frame.connect(_frame)
	if scenario == "new":
		app._start_at_desk("easy", "none", StudentCast.DEFAULT, false)
	else:
		app._continue_with_loading()
	var curtain := app.ui.loading_screen
	while app.starting(): await process_frame
	if app.session == null or app.session.world_id != "teach1":
		_fail("classroom entry failed")
		return
	report["loading_complete_ms"] = _elapsed()
	print("CAMPUS LOAD READY ", report.loading_complete_ms, " ms")
	if is_instance_valid(curtain) and curtain.is_inside_tree(): await curtain.tree_exited
	_finish_opening()
	if not headless: await RenderingServer.frame_post_draw
	report["playable_ms"] = _elapsed()
	print("CAMPUS LOAD PLAYABLE ", report.playable_ms, " ms")
	_frame()
	process_frame.disconnect(_frame)
	report["entry_worst_frame_ms"] = worst_frame_ms
	report["entry_frames_ms"] = _stats(elapsed_frames)
	report["render_cpu_ms"] = _stats(cpu_frames)
	report["render_gpu_ms"] = _stats(gpu_frames)
	report["regions_usec"] = stages
	report["classroom"] = _model_counts()
	if report.classroom.is_empty() or not app.player.enabled or paused or not app.router.school_ready():
		_fail("classroom model, collision or player control missing")
		return
	report["entry_model_regions"] = []
	report["entry_collision_shapes"] = 0
	for region: CampusWorld in app.router.resident.regions.values():
		var shapes := _shapes(region)
		if shapes == 0:
			_fail("missing active campus collision in " + region.scene_id)
			return
		report.entry_collision_shapes += shapes
		if region.geometry_ready and _meshes(region.get_node_or_null("Model")) > 0:
			report.entry_model_regions.append(region.scene_id)
	report.entry_model_regions.sort()
	for id: String in DESK_REGIONS:
		if not report.entry_model_regions.has(id):
			_fail("missing preloaded model at the desk: " + id)
			return
	if scenario == "new":
		app.save_game(true)
		if not app.saves.exists():
			_fail("test save missing")
			return

	_record_residency("teach1")
	app._stand_up()
	var classroom := app._campus_world()
	var door: Dictionary = CampusData.campus()["campus_doors"]["doors"][0]
	var port := CampusGeometry.door_port(classroom.layout, door)
	var point := CampusGeometry.to_scene(classroom.layout, (port.p as Vector2) + (port.n as Vector2) * 2.0)
	var pose := {"position": [point.x, 0.05, point.y], "yaw": CampusGeometry.yaw_from_ang(PI * .5), "pitch": 0.0}
	started = Time.get_ticks_usec()
	app.player.place(pose)
	app._campus_step(1.0 / 60.0)
	while app.session.world_id != "out" and _elapsed() < 180000.0: await process_frame
	if not headless: await RenderingServer.frame_post_draw
	report["doorway_ms"] = _elapsed()
	report["outside"] = _model_counts()
	if app.session.world_id != "out" or report.outside.is_empty() or app.settings.graphics() != settings or app.settings.get_int("quality") != quality:
		_fail("outdoor crossing, model, collision or graphics mismatch")
		return
	_record_residency("out")
	if OS.get_cmdline_user_args().has("--route"):
		report["route"] = await _route()
		if report.route.is_empty():
			_fail("buffered region route failed")
			return
	if cycles > 0:
		report["cycles"] = await _cycles(cycles, scenario)
		if report.cycles.size() != cycles:
			_fail("pause, memory trim or menu reload lost live state")
			return
	if not resource_log.is_empty():
		var trace := FileAccess.open(resource_log, FileAccess.WRITE)
		if trace == null or watched.is_empty():
			_fail("cannot record cached resources")
			return
		trace.store_string(JSON.stringify({"tier": CampusData.tier, "samples": residency}))
		trace.close()
		report["resource_trace"] = true
	print("CAMPUS LOAD RESULT ", JSON.stringify(report))
	app.return_to_menu()
	app.queue_free()
	await process_frame
	quit(0)
