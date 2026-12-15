extends "res://tests/support/test_suite.gd"


func _test_settings_rules() -> void:
	var d := GameSettings.normalize({})
	check(d["vol"] == 70 and d["sub"] == 1 and d["amb"] == 1 and d["distortion"] == 2 and d["reduce_flash"] == 1 and d["auto_brightness"] == 0 and d["bright"] == 100 and d["mouse"] == 100,
		"settings default to volume 70, medium hints, ambience on and full distortion")
	var bad := GameSettings.normalize({"vol": 250, "bright": 3, "mouse": 9999, "text": 10, "captions": 7, "quality": -1, "unknown": 5, "sub": "x"})
	check(bad["vol"] == 100 and bad["bright"] == 50 and bad["mouse"] == 250 and bad["text"] == 85 and bad["quality"] == 2 and bad["sub"] == 1 and not bad.has("captions") and not bad.has("unknown"),
		"invalid values are clamped or defaulted; obsolete and unknown settings are dropped")
	var path := _test_path.get_base_dir() + "/settings-rules.json"
	var a := GameSettings.new(path)
	check(not a.load_file(false) and a.get_int("quality") == 2, "no file: defaults")
	var t := GameSettings.new(path + ".touch")
	t.load_file(true)
	check(t.get_int("quality") == 0, "a first run on a touch device starts at 流畅")
	a.set_value("vol", 35)
	a.set_value("sub", 2)
	a.set_value("mouse", 400)
	check(a.save_file() and GameSettings.new(path).load_file() , "saves to its own file")
	var b := GameSettings.new(path)
	b.load_file()
	check(b.get_int("vol") == 35 and b.get_int("sub") == 2 and b.get_int("mouse") == 250, "a saved setting is read back, clamped")
	b.set_value("text", 140)
	b.set_value("touch_size", 120)
	b.reset_comfort()
	check(b.get_int("text") == 100 and b.get_int("touch_size") == 100 and b.get_int("vol") == 35, "restoring comfort defaults leaves sound and picture alone")
	for old_size in [70, 85]:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify({"version": 7, "values": {"ui_size": old_size, "text": 125}}))
		file.close()
		check(b.load_file() and b.get_int("ui_size") == (100 if old_size == 70 else old_size) and b.get_int("text") == 125,
			"upgrading old settings raises the former default and keeps other size choices")
	b.set_value("ui_size", 70)
	check(b.save_file() and b.load_file() and b.get_int("ui_size") == 70, "a newly selected 70 percent size stays selected")
	check(GameSettings.QUALITY_SCALE.size() == 5 and GameSettings.QUALITY_LABELS[4] == "极清" and GameSettings.SUB_MULT == [0.6, 1.0, 1.6], "five quality tiers, three hint sizes")
	for p2: String in [path, path + ".touch"]:
		if FileAccess.file_exists(p2):
			DirAccess.remove_absolute(p2)


func _test_fake_people() -> void:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path)
	app.settings = GameSettings.new(_test_path.get_base_dir() + "/settings.json")
	root.add_child(app)
	await _frames()
	app.start_new_game()
	await _frames(3)
	app.patrol().pat["safety"] = 999.0
	app.school().day = 2
	await _frames(4)
	check(not app.fake_normal().active() and app._fake_people == null, "the second day alone never changes the world")
	app.school().tt = 100
	app._reach_ending("false_normal")
	check(app.story().ended == "false_normal", "full assimilation reaches the false ending")
	if DisplayServer.get_name() != "headless":
		var cut := app._ending_cut
		check(is_instance_valid(cut) and cut.on and cut.kind == "false_normal", "assimilation starts the classroom cut")
		if is_instance_valid(cut):
			check(is_instance_valid(cut._replacement) and cut._replacement.character == app.session.character_id, "the student at the desk is the player's double")
			cut.end(true)
			check(app._campus_world().visible and app.player.camera.current, "skipping the classroom cut restores the campus and camera")
	check(app.ui.ending_panel.visible and app.ui._ending_text.text.contains("替我答到"), "the false ending card explains who answered for the player")
	app.return_to_menu()
	check(app._fake_people == null, "the false ending leaves no figures in the next run")
	app.queue_free()
	await _frames(2)


func _test_call_budget() -> void:
	var rooms := CampusData.rooms()
	var radio := BroadcastModule.new(rooms, CampusData.patrol_nav(), CampusData.campus())
	radio.reset()
	radio.set_seed(42)
	var spot := _spot("teach1", [12, 18])
	radio.b["nextCall"] = 0.0
	radio.set_context(_bctx("teach1", spot, [], {"dread_ok": false}))
	radio.tick(1.0)
	check(radio.b["current"] == null and radio.b["nextCall"] == 0.0 and _of_kind(radio.take_events(), "dread_note").is_empty(), "no roll call while the scare budget says wait: it keeps waiting")
	radio.set_context(_bctx("teach1", spot, [], {"dread_ok": true}))
	radio.tick(1.0)
	var ev := radio.take_events()
	check(radio.b["current"] != null and float(radio.b["nextCall"]) > 180.0 and _of_kind(ev, "dread_note").size() == 1 and _of_kind(ev, "dread_note")[0]["what"] == "broadcast-call", "when it is quiet the call is made, the next one 180–260 s later, and the budget is spent")


func _test_inspection_scatter() -> void:
	var rooms := CampusData.rooms()
	var cw := CampusWorld.new()
	check(not cw.scattering(), "no scatter before a check")
	cw.free()


func _test_broadcast_props() -> void:
	check(BroadcastProps.tags_for("admin2").is_empty() and BroadcastProps.tags_for("gear1").size() == 1 and BroadcastProps.tags_for("teach6").size() == 1, "the tags sit in the rooms of the sources, the key and the fuse")
	var bp := BroadcastProps.new()
	root.add_child(bp)
	bp.build(CampusData.rooms()["admin2"])
	var n0 := bp.count()
	check(n0 == 13, "the station has its door signs, amplifier, microphone and book (%d)" % n0)
	bp.set_fuse(true)
	check(bp.count() == n0, "mending the fuse only changes the sign")
	bp.build(CampusData.rooms()["teach2"])
	check(bp.count() == 0, "other rooms have no station props")
	bp.queue_free()


func _test_link_view() -> void:
	var cw := CampusWorld.new()
	cw.scene_id = "link1"
	check(CampusPortals.link_ports(CampusData.campus()["campus_link"], CampusData.rooms(), "link1").size() == 2, "the first bridge has a port at each end")
	check(CampusPortals.link_ports(CampusData.campus()["campus_link"], CampusData.rooms(), "teach5").is_empty(), "a room off the bridges has no neighbour to show")
	for floor_id in ["teach3", "teach4"]:
		check(not CampusPortals.link_ports(CampusData.campus()["campus_link"], CampusData.rooms(), floor_id).is_empty(), "new teaching bridge neighbour: " + floor_id)
	cw.free()


func _test_legacy_import() -> void:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir() + "/legacy-import/save.json")
	root.size = Vector2i(1280, 720)
	root.add_child(app)
	await _frames()
	var save := {"v": 1, "clockVersion": 2, "mode": "in", "room": "teach1", "x": 500.0, "y": 300.0, "ang": 1.0, "pitch": 0.1, "tsec": 800, "day": 3, "diff": "hard", "san": 61.5, "viol": 12,
		"stam": 40, "tt": 25, "bag": ["torch", "pill"], "hot": ["torch", null], "talent": "watch"}
	var why := app.import_legacy_save("not json")
	check(not why.is_empty() and app.session == null, "a file that is not JSON is refused and nothing starts")
	why = app.import_legacy_save(JSON.stringify(save))
	await _frames(3)
	check(why.is_empty() and app.session != null and app.school().day == 3 and absf(app.school().tsec - 800.0) < 1.0, "an old save starts a run on its day and time")
	check(absf(app.school().san - 61.5) < 12.0 and absf(app.school().viol - 12.0) < 12.0 and app.items().bag == ["torch", "pill"] and app.talent().id == "none" and app.story().diff == "hard", "an old watch run keeps its progress and drops the removed talent")
	check(app.session.world_id == "teach1" and app.runscore().legacy == 1 and app.player.enabled and not app.player.seated, "it puts you where you stood and marks the run as from an old save")
	app.queue_free()
	await _frames()


func _test_legacy_save() -> void:
	var rooms := CampusData.rooms()
	var items: Dictionary = CampusData.campus().get("items", {})
	var keys: Array = TalentModule.KEYS
	var good := {"v": 1, "clockVersion": 2, "mode": "in", "room": "teach1", "x": 500.0, "y": 300.0, "ang": 1.0, "pitch": 0.1, "tsec": 800, "day": 3, "diff": "hard", "san": 61.5, "viol": 12,
		"stam": 40, "tt": 25, "bag": ["torch", "pill", "ghost_item"], "hot": ["torch", "pill"], "talent": "watch"}
	var p := LegacySave.plan(good, rooms, items, keys)
	check(String(p["error"]).is_empty() and p["world"] == "teach1" and p["day"] == 3 and p["diff"] == "hard" and p["talent"] == "none" and is_equal_approx(float(p["san"]), 61.5), "a good old save is planned without its removed talent")
	check(p["bag"] == ["torch", "pill"] and p["dropped"] == ["ghost_item"] and p["hot"] == ["torch", "pill"], "items this version does not have are dropped, the hotbar keeps what is in the bag")
	check(not String(LegacySave.plan("nope", rooms, items, keys)["error"]).is_empty(), "something that is not an object is refused")
	check(not String(LegacySave.plan({"x": 1, "y": 2, "tsec": 2000}, rooms, items, keys)["error"]).is_empty(), "a time out of range is refused")
	var bad_room := good.duplicate()
	bad_room["room"] = "nowhere"
	check(not String(LegacySave.plan(bad_room, rooms, items, keys)["error"]).is_empty(), "an unknown room is refused")
	var out := {"mode": "out", "x": 10, "y": 20, "tsec": 700, "day": 1, "san": 500, "talent": "bogus"}
	var po := LegacySave.plan(out, rooms, items, keys)
	check(String(po["error"]).is_empty() and po["world"] == "out" and float(po["san"]) == 100.0 and po["talent"] == "none", "numbers are clamped and an unknown talent becomes none")
	var bad_clock := good.duplicate()
	bad_clock["clockVersion"] = 9
	check(not String(LegacySave.plan(bad_clock, rooms, items, keys)["error"]).is_empty(), "an unknown clock version is refused")


func _test_mirror_view() -> void:
	check(MirrorView.tier_of(90.0) == 0 and MirrorView.tier_of(55.0) == 1 and MirrorView.tier_of(30.0) == 2 and MirrorView.tier_of(10.0) == 3, "the four tiers of the mirror by SAN")
	check(is_equal_approx(MirrorView.facing(0.0, Vector2(-1, 0)), 1.0) and is_equal_approx(MirrorView.facing(PI, Vector2(-1, 0)), -1.0), "facing is 1 when squarely at the mirror")
	check(is_equal_approx(MirrorView.lateral(Vector2(10, 20), Vector2(0, 0), Vector2(-1, 0)), -20.0 * CampusGeometry.U2M) or is_equal_approx(MirrorView.lateral(Vector2(10, 20), Vector2(0, 0), Vector2(-1, 0)), 20.0 * CampusGeometry.U2M), "the sideways offset is measured along the mirror")
	var buf: Array = [[0.0, 0.1, 1.0], [0.4, 0.2, 1.0], [0.8, 0.3, 1.0], [1.2, 0.4, 1.0]]
	check(MirrorView.lagged(buf, 1.2, 0.5)[1] == 0.2 and MirrorView.lagged(buf, 1.2, 0.0)[1] == 0.4 and MirrorView.lagged(buf, 0.1, 0.5)[1] == 0.1, "a beat behind replays the position from half a second ago")
	var rooms := CampusData.rooms()
	var spots := TalesModule.new(rooms).mirrors("teach1")
	check(not spots.is_empty(), "a teaching building basin has a mirror")
	if spots.is_empty(): return
	var mv := MirrorView.new()
	root.add_child(mv)
	var spot: Dictionary = spots[0]
	var room: Dictionary = rooms["teach1"]
	mv.build(room, [spot])
	check(mv.count() == 1, "a mirror hangs over the basin")
	if mv.count() == 1:
		var centre := CampusGeometry.to_scene(room, spot["glass"])
		var mount := mv._mirrors[0]["g"] as Node3D
		check(mount.position.is_equal_approx(Vector3(centre.x, TalesModule.MIRROR["height"], centre.y)), "rendered glass shares the mirror gaze plane")
		var normal: Vector2 = spot["n"]
		mv.update(0.1, (spot["glass"] as Vector2) + normal * 14.0, (-normal).angle(), 10.0, 1.0, true)
		check((mv._mirrors[0]["arm"] as Node3D).visible, "at the lowest tier with the raise on, the arm shows")
	mv.queue_free()


func _test_canteen_view() -> void:
	var room: Dictionary = CampusData.rooms()["canteen1"]
	var ly := CanteenView.layout(room)
	check(not ly.is_empty() and (ly["lamp"] as Vector2).x > (ly["server"] as Vector2).x, "the lamp is over the counter, the server at its west head")
	check(CanteenView.layout(CampusData.rooms()["teach1"]).is_empty(), "a room without a counter has no layout")
	var cv := CanteenView.new()
	root.add_child(cv)
	cv.build(room)
	check(cv.built(), "the lamp, bowl and server are built")
	cv.update(true, Vector2(0, 0), false)
	check(cv.visible and cv._bowl.visible, "lit after lights out, with the bowl")
	cv.update(true, Vector2(0, 0), true)
	check(not cv._bowl.visible, "the bowl is gone once eaten tonight")
	cv.update(false, Vector2(0, 0), false)
	check(not cv.visible, "dark before lights out")
	cv.queue_free()


func _test_chase_dash() -> void:
	var view := CarChaseView.new()
	root.add_child(view)
	var d := CarChaseRules.new_state()
	d["distance"] = 84.0
	d["pursuit"] = 17.0
	view.update(d)
	view._process(1.0 / 60.0)
	var saved_quality := CampusLighting.quality
	CampusLighting.quality = 0
	view._mirror_wait = 0.0
	var passes := 0
	for frame in 60:
		view._process(1.0 / 60.0)
		if view._mirror.render_target_update_mode != SubViewport.UPDATE_DISABLED: passes += 1
	check(passes == 30, "low quality halves distant rear-view passes at 60 Hz")
	var first: OtherworldFigure = view._shades[0]
	var far := view._rear.global_position.distance_to(first.global_position)
	var idle_needle := view._speed_needle.rotation.z
	d["speed"] = 25.0
	d["pursuit"] = 72.0
	view.update(d)
	view._process(1.0 / 60.0)
	var near := view._rear.global_position.distance_to(first.global_position)
	view._process(1.0 / 60.0)
	check(view._mirror.render_target_update_mode == SubViewport.UPDATE_WHEN_VISIBLE,
		"close pursuit immediately restores a live rear view on low quality")
	CampusLighting.quality = saved_quality
	check(view._mirror.get_camera_3d() == view._rear and view._mirror.world_3d == view.get_world_3d(), "the left door mirror renders the actual highway")
	check(far > 55.0 and near < 10.0, "pursuers close the physical gap behind the mirror camera")
	check(view._speed_needle.rotation.z < idle_needle, "speed moves the dashboard needle")
	check(view._rear.get_cull_mask_value(CarChaseView.PURSUIT_LAYER) and not view.camera.get_cull_mask_value(CarChaseView.PURSUIT_LAYER), "the rear camera sees the pursuers and does not render the cabin recursively")
	check(view._highway.find_children("DirectionArrow", "MeshInstance3D", true, false).size() == 5,
		"the signed branches use directional graphics independent of font coverage")
	var fog_at_start := view.camera.environment.fog_density
	d["distance"] = CarChaseRules.DISTANCE - 20.0
	view.update(d)
	view._process(1.0 / 60.0)
	check(view.camera.environment.fog_density < fog_at_start and view._rear.environment == view.camera.environment,
		"the road regains its natural tint in the same environment as the mirror")
	d["distance"] = 84.0
	view.update(d)
	view._process(1.0 / 60.0)
	check(is_equal_approx(view.camera.environment.fog_density, fog_at_start), "reloading an earlier road segment restores its atmosphere")

	var gestures := preload("res://game/presentation/actors/hand_gestures.gd")
	var neutral_wheel := view.camera.global_transform.affine_inverse() * view._wheel.global_transform
	for steering: float in [-1.0, 1.0]:
		d["steering"] = steering
		view.update(d)
		view._process(1.0 / 60.0)
		var turned_wheel := view.camera.global_transform.affine_inverse() * view._wheel.global_transform
		for left: bool in [true, false]:
			var pad := gestures.finger(1.0, left, gestures.WHEEL_PAD.lin)
			var neutral := gestures.wheel(left, 0.0, 1.0)
			var turned := gestures.wheel(left, steering, 1.0)
			var grip: Vector3 = neutral.position + neutral.basis * pad
			var actual: Vector3 = turned.position + turned.basis * pad
			var expected := turned_wheel * neutral_wheel.affine_inverse() * grip
			check(actual.distance_to(expected) < .001, "the driving hand stays on its grip at full steering")
	view.free()


func _test_anomaly_traces() -> void:
	var an := AnomalyModule.new(CampusData.rooms(), {})
	var me := Vector2(100, 200)
	check(an.trace_for("rain", {}, me, "teach1", 0.0) == {"k": "puddle", "x": 100.0, "y": 200.0, "room": "teach1"} and an.trace_for("rain", {}, me, "out", 0.0)["room"] == "", "the rain leaves a puddle where you stood, outdoors it is room-less")
	check(an.trace_for("moth", {"src": {"x": 5.0, "y": 6.0}}, me, "teach1", 0.0)["k"] == "moths" and an.trace_for("moth", {}, me, "teach1", 0.0).is_empty(), "moths leave the dead ones at their source, none without a source")
	check(an.trace_for("cup", {"phase": 2, "lx": 1.0, "ly": 2.0}, me, "teach1", 0.0)["room"] == "" and an.trace_for("cup", {"phase": 1}, me, "out", 0.0).is_empty(), "the cup lands outdoors and only after it fell")
	check(an.trace_for("necker", {}, me, "out", 300.0)["x"] == 300.0 and an.trace_for("blackout", {}, me, "out", 0.0).is_empty(), "the necker leaves marks on the fence, a blackout leaves none")
	for i in 45:
		an.traces.append({"k": "dust", "x": 0.0, "y": 0.0, "room": ""})
		while an.traces.size() > AnomalyModule.TRACE_MAX:
			an.traces.pop_front()
	check(an.traces.size() == 40, "at most 40 are kept")
	check(Traces.dynamic_for([{"k": "dust", "room": "teach1"}, {"k": "dust", "room": ""}], "teach1").size() == 1 and Traces.dynamic_for([{"k": "dust", "room": ""}], "out").size() == 1, "each scene shows its own leftovers")


func _test_model_tiers() -> void:
	var was := CampusData.tier
	CampusData.tier = CampusData.DEFAULT_TIER
	check(CampusData.scene_path("teach1") == CampusData.SCENE_DIR + "teach1.glb" and CampusData.tiers_available().has(CampusData.DEFAULT_TIER), "the default tier loads from the usual folder")
	CampusData.tier = 0
	check(CampusData.scene_path("teach1") == "res://assets/campus_q0/scenes/teach1.glb" and CampusData.tiers_available() == [0, 1, 2, 3], "all four supported model tiers are exported and tier 0 loads its own model")
	var source := CampusData.scene_path("teach1")
	var rebuilt := CampusData.decode_model(FileAccess.get_file_as_bytes(source), source)
	var imported := CampusData.instantiate_model("teach1")
	check(rebuilt != null and imported != null, "the classroom loads from both the imported and original model")
	if rebuilt != null and imported != null:
		check(rebuilt.find_children("*", "MeshInstance3D", true, false).size() == imported.find_children("*", "MeshInstance3D", true, false).size(), "the Android recovery classroom has every mesh")
		for child in imported.get_children():
			if child.has_meta("extras") and child.get_meta("extras").has("door_key"):
				var door := rebuilt.get_node_or_null(NodePath(child.name))
				check(door != null and door.get_meta("extras", {}) == child.get_meta("extras"), "source geometry preserves the door and its gameplay metadata")
	if rebuilt != null: rebuilt.free()
	if imported != null: imported.free()
	CampusData.tier = 3
	check(CampusData.scene_path("lab2") == "res://assets/campus_q3/scenes/lab2.glb" and ResourceLoader.exists(CampusData.scene_path("stair_garage")), "every scene exists in every tier, stairwells included")
	for t in [0, 1, 3]:
		CampusData.tier = t
		var n := 0
		for id: String in CampusData.room_ids():
			if ResourceLoader.exists(CampusData.scene_path(id)) and CampusData.scene_path(id).contains("campus_q%d" % t):
				n += 1
		check(n == CampusData.room_ids().size(), "tier %d has a model for every authored room (%d)" % [t, n])
	CampusData.tier = 4
	check(CampusData.scene_path("teach1") == "res://assets/campus_q3/scenes/teach1.glb", "retired model tier 4 safely resolves to tier 3")
	CampusData.tier = was


func test_opening_asset_recovery() -> void:
	var view := ClassmatesView.new()
	view.normal = true
	var actor := Node3D.new()
	view.add_child(actor)
	var uniforms := ClassmatesView._uniforms
	var key := ClassmatesView._seat_key
	ClassmatesView._uniforms = []
	ClassmatesView._seat_key = CampusData.actor_key("cast/classmates")
	view._show_mode({"actor": actor, "node": view, "kind": "sit", "teacher": false, "seat": 4, "civilian": null})
	check(actor.visible, "an unreadable uniform library leaves the pupil visible without indexing an empty array")
	ClassmatesView._uniforms = uniforms
	ClassmatesView._seat_key = key
	view.free()
	var paths := PackedStringArray(["cast/classmates",
			"cast/teacher", OtherworldFigure.DIRECTORY % "sit"])
	for id: String in StudentCast.IDS:
		paths.append("cast/%s" % id)
	for base: String in paths:
		var path := CampusData.actor_key(base)
		var scene := CampusData.decode_actor(FileAccess.get_file_as_bytes(path), path)
		check(scene != null and scene.can_instantiate(), "the reviewed cast model can be decoded and packed: " + path)
		if scene == null or not scene.can_instantiate(): continue
		var rebuilt := scene.instantiate()
		check(not rebuilt.find_children("*", "MeshInstance3D", true, false).is_empty(), "recovered pupils and opening actors retain their meshes: " + path)
		var playable := StudentCast.valid(path.get_file().get_basename())
		if path.ends_with("/teacher.glb") or playable:
			var animation := rebuilt.find_child("AnimationPlayer", true, false) as AnimationPlayer
			check(animation != null and animation.has_animation("read" if path.ends_with("/teacher.glb") else "sit"), "the opening can play the original animation on the recovered model")
			check(not rebuilt.find_children("*", "Skeleton3D", true, false).is_empty(), "the opening actor keeps a poseable skeleton")
		if playable:
			var skin_found := false
			var fabric_found := false
			for part: MeshInstance3D in rebuilt.find_children("*", "MeshInstance3D", true, false):
				for i in part.mesh.get_surface_count():
					var mat := part.mesh.surface_get_material(i) as BaseMaterial3D
					if mat == null or mat.albedo_texture == null: continue
					if mat.resource_name == "Skin": skin_found = true
					if mat.resource_name.contains("casualsuit") and mat.normal_enabled and mat.normal_texture != null:
						fabric_found = true
			check(skin_found and fabric_found, "the standalone student GLB restores its skin and fabric textures: " + path)
		rebuilt.free()


func _test_weather_fx() -> void:
	check(WeatherFx.wetness(0.0) == 0.0 and WeatherFx.wetness(5.0) == 0.5 and WeatherFx.wetness(30.0) == 1.0, "the puddles fill in ten seconds")
	check(WeatherFx.threat(0.0, false) == 0.0 and WeatherFx.threat(6.5, false) == 1.0 and WeatherFx.threat(4.5, true) == 1.0 and WeatherFx.threat(3.0, true) > WeatherFx.threat(3.0, false), "the swarm closes in faster on nightmare")
	var rain := WeatherFx.new()
	root.add_child(rain)
	rain.setup_rain(Vector3.ZERO)
	for i in 30:
		rain.update_rain(0.05, Vector3.ZERO, 0.0)
	check(rain._seeds.size() == int(WeatherFx.RAIN_COUNTS[CampusData.tier]) and rain._puddles.size() == 9, "the rain has its drops and puddles at the selected quality")
	var seen := 0
	for m in rain._rings:
		seen += 1 if m.visible else 0
	check(seen > 0, "drops that land spread rings (%d)" % seen)
	rain.queue_free()
	var swarm := WeatherFx.new()
	root.add_child(swarm)
	swarm.setup_moths(Vector3(2, 0, 3))
	for i in 40:
		swarm.update_moths(0.05, Vector3(0, 1.7, 0), 6.5, false)
	var nearest := 99.0
	for m: Dictionary in swarm._moths:
		nearest = minf(nearest, (m["p"] as Vector3).distance_to(Vector3(0, 1.7, 0)))
	check(nearest >= 0.34 and swarm.distance < 3.0, "the swarm is drawn onto you but never onto your face (nearest %.2f m, mean %.2f)" % [nearest, swarm.distance])
	swarm.queue_free()


func _test_traces() -> void:
	check(Traces.for_scene("garage1").size() == 1 and Traces.for_scene("out").size() == 1 and Traces.for_scene("teach2").is_empty(), "each fixed trace belongs to one scene")
	var tr := Traces.new()
	root.add_child(tr)
	tr.build("garage1", CampusData.rooms()["garage1"])
	var prints := tr.get_children().filter(func(n: Node) -> bool: return n is MeshInstance3D and n.mesh is BoxMesh)
	check(prints.size() == 52 and tr.has_node("ConcreteJoint"), "26 pairs of shoe prints run alongside the garage crack")
	tr.build("teach1", CampusData.rooms()["teach1"])
	var scratches := tr.get_children().filter(func(n: Node) -> bool: return n is MeshInstance3D and n.visible and n.mesh is BoxMesh)
	check(scratches.size() == 5 and tr.has_node("Trace_M01"), "five scratches and a moisture mark by the toilet door")
	tr.queue_free()


func _test_phantoms() -> void:
	var ph := Phantoms.new()
	root.add_child(ph)
	var room: Dictionary = CampusData.rooms()["teach1"]
	var cam := Vector3(17.3, 1.7, 1.4)
	var stand := func(_w: Vector2) -> bool: return true
	ph.hallucinate(1.0, true, 80.0, cam, 0.0, room, 0.0, stand)
	check(not ph.hallu_visible() and ph._hallu == null, "no hidden mesh is built while SAN is above 32")
	var seen := false
	for i in 120:
		ph.hallucinate(1.0, true, 10.0, cam, 0.0, room, 0.0, stand)
		seen = seen or ph.hallu_visible()
	check(seen, "a low SAN brings the figure at the edge of the view")
	# Turning to it takes it away at once.
	ph._hallu.visible = true
	var a_to := atan2(ph._hallu.position.z - cam.z, ph._hallu.position.x - cam.x)
	ph.hallucinate(0.01, true, 10.0, cam, a_to, room, 0.0, stand)
	check(not ph.hallu_visible(), "looking at it makes it gone")
	ph.apparition(1.0, false, true, false, 50.0, cam, 0.0, room, 0.0, stand, func(_a: Vector2, _b: Vector2) -> bool: return true)
	check(not ph.appar_visible() and ph._appar == null, "no invisible corridor rig allocated on entry")
	var shown := false
	for i in 200:
		ph.apparition(1.0, true, true, false, 50.0, cam, 0.0, room, 0.0, stand, func(_a: Vector2, _b: Vector2) -> bool: return true)
		shown = shown or ph.appar_visible()
	check(shown, "the far figure appears in the dark")
	ph.apparition(0.1, true, true, true, 50.0, cam, atan2(ph._appar.position.z - cam.z, ph._appar.position.x - cam.x), room, 0.0, stand, func(_a: Vector2, _b: Vector2) -> bool: return true)
	check(not ph.appar_visible() or ph._appar_life > 0.0, "the torch on it can send it away")
	ph.show_smile("behind", cam, 0.0)
	check(ph.smile_mode() == "behind" and absf(ph._smile.position.x - (cam.x + 1.7)) < 0.001, "the smile stands 1.7 m behind")
	ph.tick_smile(3.0, cam)
	check(ph.smile_mode() == "", "and fades after 2 s")
	ph.show_smile("jump", cam, 0.0)
	ph.tick_smile(0.2, cam)
	check(ph._smile.scale.x > 0.9 and ph._smile.scale.x < 0.93, "the jump smile fills the view within 0.18 s")
	ph.queue_free()


func _test_chalk_texture() -> void:
	for sym: String in ChalkTexture.SYMBOLS:
		var img := ChalkTexture.image(sym)
		var inked := 0
		for y in range(0, ChalkTexture.SIZE, 2):
			for x in range(0, ChalkTexture.SIZE, 2):
				if img.get_pixel(x, y).a > 0.3:
					inked += 1
		check(img.get_width() == 128 and inked > 150 and inked < 2500, "the chalk picture of %s is drawn (%d inked samples)" % [sym, inked])
	check(ChalkTexture.image("x").get_pixel(64, 64).a > 0.0 and ChalkTexture.image("x").get_pixel(2, 64).a == 0.0, "the picture is transparent away from the strokes")
	check(MarksModule.SYMS.size() == ChalkTexture.SYMBOLS.size(), "every mark symbol has a chalk picture")


func _test_chalk_notes() -> void:
	var room: Dictionary = CampusData.rooms()["teach1"]
	var w := Vector2(float(room["ox"]) + 48.5 * float(room["tw"]), float(room["oy"]) + 11.5 * float(room["th"]))
	var west := ChalkNotes.spot(room, w, Vector2(-1, 0))
	check(String(west["kind"]) == "wall" and int(west["nx"]) == -1 and int(west["d"]) <= 6, "the forecast finds the wall ahead (the front wall with the board)")
	check(String(ChalkNotes.spot(room, w, Vector2(0, 1))["kind"]) == "wall" and String(ChalkNotes.spot({}, w, Vector2(1, 0))["kind"]) == "floor", "a wall within six tiles, else the floor")
	check(is_equal_approx(ChalkNotes.skip_interval(12.0), 5.024) and ChalkNotes.skip_interval(100.0) == 1.0, "truancy writing comes faster with violation, at most once a second")
	check(ChalkNotes.skip_active(true, 12.0, false) and not ChalkNotes.skip_active(true, 10.0, false) and ChalkNotes.skip_active(true, 10.0, true) and not ChalkNotes.skip_active(true, 7.0, true) and not ChalkNotes.skip_active(false, 50.0, true), "truancy writing starts at 12, stays above 8, needs a wrong place")
	var cn := ChalkNotes.new()
	root.add_child(cn)
	check(cn.update_forecast(true, "10:15", room, w, Vector2(-1, 0), Vector3.ZERO, 0.1) and cn.forecast_text() == "10:15", "the forecast is written")
	cn.update_forecast(false, "", room, w, Vector2(-1, 0), Vector3.ZERO, 0.1)
	check(not cn.has_forecast(), "and wiped when no anomaly is coming")
	for i in 40:
		cn.update_skip(10.0, true, 60.0, room, Vector3(0, 0, 0))
	check(cn.skip_count() > 0 and cn.skip_count() <= ChalkNotes.MAX_SKIP, "the truancy writing is capped at 28")
	cn.update_skip(0.1, false, 0.0, room, Vector3.ZERO)
	check(cn.skip_count() == 0, "and wiped when the violation falls")
	cn.queue_free()


func _test_day_banner() -> void:
	var facade := DayBanner.facade(CampusData.layout("out"))
	var at := facade * DayBanner.HANG_POSITION
	check(at.is_equal_approx(Vector3(115.5, 5.55, 226.0 - .82)), "the second-floor banner hangs outside the teaching building's north wall")
	check(facade.basis.z.is_equal_approx(Vector3.FORWARD), "the lettering and the dismissal shot face the northern approach")
	check(DayBanner.facade({}) == Transform3D.IDENTITY, "no building, no facade")


func _test_death_cg() -> void:
	for c: String in DeathCG.CAUSES:
		check((StoryModule.DURATIONS.has(c) or DeathCG.LENGTH.has(c)) and DeathCG.has(c), "death scene %s has a duration and a scene" % c)
	check(DeathCG.duration("misread", 2.0) == 5.6 and DeathCG.duration("trash", 3.6) == 5.6, "the broadcast and closed-bin scenes retain their 5.6-second timelines")
	check(DeathCG.has("window_gaze") and DeathCG.has("paper_sender") and DeathCG.has("campus_fall"), "the window figure, paper plane and campus fall retain their dedicated scenes")
	check(not DeathCG.has("unknown") and DeathCG.seg(0.5, 0.0, 1.0) == 0.5 and DeathCG.seg(-1.0, 0.0, 1.0) == 0.0 and DeathCG.ss(0.5, 0.0, 1.0) == 0.5 and DeathCG.ss(2.0, 0.0, 1.0) == 1.0, "the easing helpers clamp")


func _test_scene_beats() -> void:
	# The beat sounds of the death, ending and opening scenes (old SFX.door / sting / vanish / smile / bigBell / crackle / engine / hum / blink / wake).
	var cg := DeathCG.new()
	var fired := [0]
	cg.snd("foley.door")  # silent without audio: no error
	cg.cue("x", 1.0, 1.5, func() -> void: fired[0] += 1)
	cg.cue("x", 2.0, 1.5, func() -> void: fired[0] += 1)
	check(fired[0] == 1, "a beat fires once, when its time comes")
	var bank: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(AudioFx.INDEX)) as Dictionary)["sfx"]
	var ids: Array = bank.keys()
	for sound_id: String in ["foley.door", "threat.sting", "foley.vanish", "threat.smileBack", "threat.smileJump", "event.bigBell", "world.crackle", "scene.engine", "scene.hum", "scene.cyberEnd", "ui.click", "ui.blink", "foley.wake"]:
		check(ids.has(sound_id), "beat sound %s is in the bank" % sound_id)
	cg.free()


func _test_portal_device() -> void:
	# The portal rig (model/portal.js): states base -> ready -> charge -> open -> enter.
	var dev := PortalDevice.new()
	dev.build(16)
	check(is_equal_approx(dev.ring_y, 0.935 + 0.05 + 0.06 + 0.62), "the ring centre stands above the bench top (%.3f)" % dev.ring_y)
	check(not dev._inner.visible and not (dev._parts["coil"] as Node3D).visible and (dev._sockets["coil"] as Node3D).visible, "base: sockets only, nothing inside the ring")
	var lamp := (dev._leds["lens"] as MeshInstance3D).material_override as StandardMaterial3D
	var idle_glow := lamp.emission_energy_multiplier
	dev.set_state("ready")
	check(lamp.emission_enabled and lamp.emission_texture != null and lamp.emission_energy_multiplier > idle_glow and not (dev._parts["lens"] as Node3D).visible,
		"ready: the textured socket lamps are on")
	dev.set_state("charge", 0.4)
	var closed := 0
	for r: MeshInstance3D in dev._rails:
		closed += 1 if r.visible else 0
	check((dev._parts["coil"] as Node3D).visible and not (dev._sockets["coil"] as Node3D).visible and closed == 2 and not dev._inner.visible, "charge 0.4: parts fitted, two of three rails closed, door still shut")
	dev.set_state("charge", 0.8)
	check(dev._inner.visible and dev._inner.scale.x > 0.2 and dev._inner.scale.x < 1.0, "charge 0.8: the door starts to open")
	dev.set_state("open")
	check(dev._inner.visible and is_equal_approx(dev._inner.scale.x, 1.0), "open: the whole door")
	dev.tick(0.1)
	check(dev._coil_mat.emission.r > 0.0, "the coil pulses once powered")
	dev.set_state("enter", 1.0)
	var top: StandardMaterial3D = dev._layers[2].material_override
	check(top.albedo_color.a > 0.35, "enter: the inside brightens (%.2f)" % top.albedo_color.a)
	var tb := PortalDevice.bench_spot(CampusData.layout("lab1"))
	check(tb != Vector2.ZERO, "the rig stands on the lab's first bench tile")
	dev.free()
	for prop_name: String in ["server_rack", "server_console", "speaker_box", "locker_bank_4", "window_in_150", "desk_computer", "chair_office"]:
		check(ResourceLoader.exists("res://assets/campus/props/%s.glb" % prop_name), "the cyber ending's prop %s is exported" % prop_name)
	check(ResourceLoader.exists(CampusData.actor_key(OtherworldFigure.DIRECTORY % "patroller")), "the current patroller's model is exported for the corridor")


func _test_ending_cut() -> void:
	check(EndingCut.has("face") and EndingCut.has("international") and EndingCut.has("dismissal") and EndingCut.has("portal") and EndingCut.has("cyber") and EndingCut.has("car"), "only the ported endings have a live scene")
	check(EndingCut.needs_outdoor("face") and EndingCut.needs_outdoor("international"), "both gate endings use the real outdoor campus")
	check(EndingCut.intl_stage(4.9) == 0 and EndingCut.intl_stage(5.0) == 1 and EndingCut.intl_stage(10.0) == 2 and EndingCut.intl_stage(15.0) == 3 and EndingCut.intl_edge(5.0) == 1.0 and EndingCut.intl_edge(6.0) == 0.0 and is_equal_approx(EndingCut.intl_edge(19.6), 0.5), "the four stages and the fades between them")
	check(EndingCut.intl_caption(0, "multilingual").begins_with("「Alle da?」") and EndingCut.intl_caption(0, "exam").begins_with("队尾的人回头") and EndingCut.intl_caption(3, "exam").contains("武汉大学附属中学"), "the qualification branches lead to the same reception pass")
	check(EndingCut.face_lamp(0.1) == Color("#d23a2e") and EndingCut.face_lamp(0.2) == Color("#61d693"), "the gate's lamp is red, then green")
	check(EndingCut.face_fade(0.1) == 0.0 and EndingCut.face_fade(0.3) == 1.0 and is_equal_approx(EndingCut.face_fade(0.33), 0.5) and EndingCut.face_fade(0.6) == 0.0 and is_equal_approx(EndingCut.face_fade(0.95), 0.5), "black after the beep, clear outside, black at the end")
	check(EndingCut.dis_stage(3.1) == 0 and EndingCut.dis_stage(8.0) == 2 and EndingCut.dis_stage(12.0) == 3 and EndingCut.dis_edge(4.0) == 1.0 and EndingCut.dis_edge(10.0) == 0.0 and EndingCut.dis_caption(12.5).contains("北门外"), "the four stages of the dismissal, fades and captions")
	check(EndingCut.dis_caption(14.0).contains("北门外") and EndingCut.dis_caption(17.0).contains("现实中的教学楼"), "dismissal watches the crowd from the real gate before looking up at the school")
	check(EndingCut.portal_state(0.2)["charge"] < 1.0 and not EndingCut.portal_state(0.2)["open"] and EndingCut.portal_state(0.5)["open"] and EndingCut.portal_state(0.5)["enter"] == 0.0 and EndingCut.portal_state(1.0)["enter"] == 1.0, "the device charges, opens, then is entered")
	var pc := EndingCut.portal_camera(0.55, Vector3.ZERO, 1.6)
	var pe := EndingCut.portal_camera(1.0, Vector3.ZERO, 1.6)
	check(pc["from"].z > EndingCut.portal_camera(0.5, Vector3.ZERO, 1.6)["from"].z - 0.001 and pe["from"].z < 0.2 and is_equal_approx(pe["from"].y, 1.6), "the camera steps back half a pace, then pushes through the ring")
	check(EndingCut.cy_stage(3.1) == 0 and EndingCut.cy_stage(3.2) == 1 and EndingCut.cy_stage(7.2) == 2 and EndingCut.cy_stage(11.2) == 3 and EndingCut.cy_log_lines(0.2) == 0 and EndingCut.cy_log_lines(2.8) == 6, "the four stages and the console log lines")
	check(EndingCut.cy_flicker_on(3.25) and not EndingCut.cy_flicker_on(3.2 + 0.11) and EndingCut.cy_flicker_on(EndingCut.cy_flicker_end() + 1.0) and is_equal_approx(EndingCut.cy_flicker_end(), 3.2 + 1.97), "the tube lights flicker two short one long, then settle")
	check(EndingCut.cy_archive_steps(7.0) == 0 and EndingCut.cy_archive_steps(7.4) == 1 and EndingCut.cy_archive_steps(10.3) == 9 and EndingCut.cy_fade(3.2) == 1.0 and EndingCut.cy_fade(5.0) == 0.0 and EndingCut.cy_fade(16.0) == 1.0, "the archive fills line by line, fades between stages")
	check(EndingCut.car_lights(0.03) == 0.0 and EndingCut.car_lights(0.5) == 1.0 and not EndingCut.car_thing_visible(0.03) and not EndingCut.car_thing_visible(0.3) and EndingCut.car_fade(0.1) == 0.0 and EndingCut.car_fade(0.33) > 0.4 and EndingCut.car_fade(0.5) == 0.0 and is_equal_approx(EndingCut.car_fade(0.95), 0.5), "the garage lights flicker, something shows in the flicker only, black between garage and gate")
	var g := EndingCut.gate_scene(CampusData.campus(), "w")
	check(Vector2(g.x,g.z).is_equal_approx(CampusGeometry.to_scene(null,CampusGeometry.gate_center(CampusData.campus(),"w"))), "the gate is placed from the campus plan")


func _check_garage_face(live: OtherworldFigure, cut: OtherworldFigure) -> void:
	var cycle := live._face_cycle
	check(cycle != null and cycle.material != null, "garage face resolves its imported ash material")
	if cycle == null or cycle.material == null: return
	check(live.face.get_surface_override_material(0) == cycle.material and live.face.get_surface_override_material(1) == null and cut.face.get_surface_override_material(0) == null, "only the live shadow's skin changes, never its eyes or the cutscene's shared mesh")
	check(cycle.material.get_shader_parameter(&"ash") != null and cycle.material.get_shader_parameter(&"detail") != null, "garage face preserves both textures")
	var previous := -1.0
	for san in [100., 75., 50., 25., 0.]:
		var normal := OtherworldFigure.GarageFaceCycle.white_seconds(false, san)
		var hard := OtherworldFigure.GarageFaceCycle.white_seconds(true, san)
		check(normal > previous and hard > normal, "lower SAN and harder difficulty lengthen the white phase at %s" % san)
		previous = normal
	cycle._hold = .1
	cycle.advance(.30, true, 0., true)
	check(cycle._amount > 0.0 and cycle._amount < .5, "reduced flash fades slowly")
	cycle.advance(.65, true, 0., true)
	var hold := cycle._hold
	check(is_equal_approx(hold, 3.25) and cycle.material.get_shader_parameter(&"white_phase") == 1., "nightmare at zero SAN holds full white")
	cycle.advance(0., false, 100., false)
	check(cycle._hold == hold, "the garage clock pauses with gameplay")
	cycle.advance(hold + .17, false, 100., false)
	check(cycle.material.get_shader_parameter(&"white_phase") == 0. and cycle._hold >= .85 and cycle._hold <= 4.1, "black returns for a bounded random interval")
	cycle.advance(cycle._hold + .17, false, 100., false)
	check(is_equal_approx(cycle._hold, .8), "the next cycle samples current SAN")
	cycle.advance(cycle._hold + .66, false, 100., true)
	check(cycle._hold >= 2.2 and cycle._hold <= 5.2, "reduced flash increases the black interval")


func test_cinematic_cast() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var world := CampusWorld.new()
	world.archive_backdrop = true
	stage.add_child(world)
	var ui: GameUI = preload("res://game/presentation/ui/game_ui.tscn").instantiate()
	stage.add_child(ui)
	var player: PlayerController = preload("res://game/presentation/actors/player.tscn").instantiate()
	stage.add_child(player)
	for id: String in ["international", "dismissal", "false_normal", "face", "cyber", "car", "knife", "beast"]:
		var cut := EndingCut.new()
		stage.add_child(cut)
		cut.begin(id, world, CampusData.campus(), player, ui, Callable(), {"character": "xu"})
		match id:
			"international":
				cut.tick(1.5)
				var visitor: StudentAvatar = cut._walk[0]
				check(visitor.skeleton != null and visitor.character != "xu" and visitor.animation.current_animation == "walk", "the exchange group walks with the modern rigs and excludes the player")
			"dismissal":
				cut.tick(5.0)
				var student: Dictionary = cut._students[0]
				check(student.seated is OtherworldFigure and student.standing.visible and student.standing.animation != null, "dismissal reuses both live classroom poses")
				cut.tick(4.0)
				check(cut._line[0].animation.current_animation == "walk", "the dismissal stairwell figures play a walk cycle")
				cut.tick(5.0)
				check(cut._walkers[0] is StudentAvatar and cut._walkers[0].animation.current_animation == "walk", "the ordinary pupils outside the gate use the animated student rig")
			"false_normal":
				check(cut._replacement.character == "xu" and cut._replacement.skeleton != null and cut._replacement_arm.size() == 2 and cut._false_room.students.size() > 0, "the assimilation classroom uses the selected player model and current ordinary classmates")
			"face":
				cut.tick(6.0)
				check(cut._figs[0] is OtherworldFigure and cut._figs[0].visible, "the whitelist gate reveals the current otherworld figures")
			"cyber":
				cut.tick(4.0)
				check(cut._tall.animation != null and cut._tall.animation.current_animation == "idle", "the shutdown scene poses the current rigged patroller")
			"car":
				var shadow := cut._thing as OtherworldFigure
				world.show_garage_shadow(true, Vector2.ZERO, 0.0)
				check(shadow != null and shadow.face.has_node("LuminousGrin") and shadow.face.rotation == world._garage_shadow.face.rotation, "the garage cut uses the gameplay shadow's luminous face")
				_check_garage_face(world._garage_shadow, shadow)
				world.show_garage_shadow(false, Vector2.ZERO, 0.0)
				cut.tick(6.0)
				check(cut._walk[0].animation.current_animation == "walk", "the crowd in the vehicle cut actually walks")
			"knife":
				check(cut._knife.stages[0].get_children().any(func(node: Node) -> bool: return node is OtherworldFigure), "the knife ending uses the current otherworld teacher")
				check(cut.cam.environment != null and not cut.cam.environment.fog_enabled, "the current teacher is presented in the stage's fog-free environment")
			"beast":
				cut.tick(5.5)
				check(cut._beast.figure.animation.current_animation == "walk", "the classroom escape uses the current moving figure")
		cut.cancel()
		cut.queue_free()
		await _frames(1)
	stage.queue_free()
	await _frames(2)


func _test_opening() -> void:
	check(OpeningCut.duration(false) == 26.0 and OpeningCut.duration(true) == 11.0 and OpeningCut.story_time(0.0, true) == OpeningCut.SHORT_FROM and OpeningCut.story_time(1.0, true) == 1.0 and OpeningCut.story_time(0.5, false) == 0.5,
		"the opening is 26 s, the short version 11 s starting at the fourth part")
	for character: String in StudentCast.IDS:
		var name := String(StudentCast.PEOPLE[character]["name"])
		var full := OpeningStory.captions(character, false)
		var brief := OpeningStory.captions(character, true)
		check(OpeningCut.line_at(0.1, full).contains(name) and OpeningCut.line_at(0.22, full) == "" and OpeningCut.line_at(0.95, full).contains("名牌"), "the full storyboard introduces the selected student")
		check(OpeningCut.line_at(0.65, brief).contains(name) and OpeningCut.line_at(0.98, brief).contains("名牌"), "the abbreviated opening still gives a name and a destination")
		var pages := OpeningStory.pages(character)
		check(pages[2].contains(name) and pages[3].contains("交了卷") and pages[4].contains("醒来"), "signed exam, sleep and wake in that order")
		check(OpeningStory.background(character).contains("保安岗") and OpeningStory.background(character, true).contains("队友"), "notebook identifies the next lead in both modes")
	check(OpeningCut.mate_pose("still", 0.0, 0.5, 0.0, 0.2) == Vector2.ZERO and OpeningCut.mate_pose("write", 0.08, 0.5, 0.0, 0.8) == Vector2.ZERO and OpeningCut.mate_pose("write", 0.08, 0.5, 0.0, 0.2).x > 0.0 and is_equal_approx(OpeningCut.mate_pose("turn", 0.08, 0.5, 1.0, 0.2).x, 0.02), "mates write, turn a page or stay, and sit up straight again after 70%")
	check(OpeningCut.ease_k(-1.0) == 0.0 and OpeningCut.ease_k(2.0) == 1.0 and is_equal_approx(OpeningCut.ease_k(0.5), 0.5), "the easing is clamped")
	check(OpeningCut.wake_stare(.81) == 0.0 and OpeningCut.wake_stare(.87) == 1.0 and OpeningCut.wake_stare(.93) == 0.0, "the whole classroom turns only after the camera wakes, then faces forward again")


func _test_hands() -> void:
	check(HandsView.uses(true, true, true, true) == {"L": "brolly", "R": "torch"} and HandsView.uses(false, false, true, true) == {"L": "phone", "R": ""}
		and HandsView.uses(false, true, true, true) == {"L": "brolly", "R": "phone"} and HandsView.uses(true, true, true, false) == {"L": "", "R": ""},
		"the umbrella takes the left, the torch the right, the phone the free hand; nothing when hidden")
	var hv := HandsView.new()
	root.add_child(hv)
	hv.update(0.1, true, false, true, true, false, false)
	check(hv.held("R") == "torch" and hv.held("L") == "phone" and hv.get_child_count() == 2, "the hands are built from the exported models")
	hv.update(0.1, false, false, false, true, false, false)
	check(hv.held("R") == "" and hv.held("L") == "", "putting things away empties the hands")
	hv.update(0.1, true, false, false, true, false, false)
	hv.light(2.0, Color("#ffd9a0"), true)
	check(hv._fill != null and hv._fill.light_cull_mask == CampusLighting.HAND_LAYER and is_equal_approx(hv._fill.light_energy, HandsView.fill_energy(2.0, true)) and hv._fill.light_energy > HandsView.fill_energy(2.0, false), "the hands have their own near light, with the torch lit it is stronger")
	check(CampusLighting.WORLD_LIGHT_MASK & CampusLighting.HAND_LAYER == 0 and hv._lens.size() == 2 and hv._lens[0].albedo_color == Color("#fff2c8"), "the world's lights skip the hand layer; the torch lens shines warm")
	hv.light(2.0, Color.WHITE, false)
	check(hv._lens[0].albedo_color == Color("#30343a") and hv._lens[1].albedo_color == Color("#3a3e44"), "an unlit torch has a dark lens and bulb")
	hv.queue_free()


func _test_dev_tools() -> void:
	var pt := Playtest.new(_test_path.get_base_dir() + "/playtest-test.json")
	pt.event("无效", "没开始不记")
	check(pt.export().is_empty(), "nothing is recorded before it starts")
	pt.start({"vol": 70}, Vector2i(1280, 720))
	pt.frame(0.016, "play")
	pt.frame(0.2, "play")
	pt.frame(1.0, "menu")
	pt.event("事实", "lesson", {"day": 2})
	check(pt.note("  回头看了一眼  ", {}) and not pt.note("   ", {}), "an observer's note is kept, a blank one is not")
	var ex := pt.export()
	check(is_equal_approx(float(ex["seconds"]["play"]), 0.216) and is_equal_approx(float(ex["seconds"]["menu"]), 1.0) and ex["frameIntervals"]["under25ms"] == 1 and ex["frameIntervals"]["over100ms"] == 1,
		"seconds by mode and the frame bins (play only)")
	for i in 520:
		pt.event("x", str(i))
	check((pt.data["events"] as Array).size() == Playtest.MAX_EVENTS and int(pt.data["discardedEvents"]) > 0, "at most 500 events, the oldest dropped")
	pt.stop()
	check(FileAccess.file_exists(pt.path) and not pt.recording, "stopping writes the log")
	var idx: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/audio/index.json"))
	var dp := DebugPanel.new(idx as Dictionary)
	var total := 0
	for c: Variant in dp._cats:
		total += dp.ids_of(String(c)).size()
	check(total == dp.sfx().size() and total > 100, "the sound audition lists the whole bank by category (%d)" % total)
	dp.free()


func _test_duty_roster_lifecycle() -> void:
	if DisplayServer.get_name() == "headless":
		return
	await _frames(3)
	DutyRoster._cache.clear()
	var roster := DutyRoster.new()
	root.add_child(roster)
	roster.setup(CampusData.rooms()["teach1"])
	roster.update(1, 2)
	for _i in 12:
		await _frames(1)
		if roster.boards[0].material_override != null:
			break
	check(roster.boards[0].material_override != null and roster._busy,
		"the first roster is visible while the next classroom board is rendering")
	var old_material: WeakRef = weakref(roster.boards[0].material_override)
	var old_roster: WeakRef = weakref(roster)
	roster.queue_free()
	await _frames(3)
	check(old_roster.get_ref() == null and old_material.get_ref() == null,
		"removing a room during a roster draw releases its owner and rendered materials")
	roster = DutyRoster.new()
	root.add_child(roster)
	roster.setup(CampusData.rooms()["teach1"])
	roster.update(2, 2)
	roster.update(4, 3) # An in-flight update must not leave the previous tier on the wall.
	for _i in roster.boards.size() * 4 + 4:
		await _frames(1)
		if not roster._busy:
			break
	check(not roster._busy and roster.boards.all(func(b: MeshInstance3D) -> bool:
		return b.visible and b.material_override != null), "all classroom rosters finish after the tier changes")
	roster.update(0, 3)
	check(not roster._busy and roster.boards.all(func(b: MeshInstance3D) -> bool: return not b.visible),
		"tier zero hides the rewritten boards and cancels pending work")
	roster.queue_free()
	await _frames(3)


func test_ending_direction() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var world := CampusWorld.new()
	world.archive_backdrop = true
	stage.add_child(world)
	var ui: GameUI = preload("res://game/presentation/ui/game_ui.tscn").instantiate()
	stage.add_child(ui)
	var player: PlayerController = preload("res://game/presentation/actors/player.tscn").instantiate()
	stage.add_child(player)
	_check_four_stage_endings(stage,world,player,ui)
	for id: String in RealityWake.ROUTES:
		var cut := EndingCut.new()
		stage.add_child(cut)
		cut.begin(id,world,CampusData.campus(),player,ui,Callable(),{"character":"xu"})
		cut.tick(float(EndingCut.DEFS[id].dur)-1.38)
		check(is_instance_valid(cut._wake) and cut._wake.visible and cut._wake._name == OpeningStory.student_name("xu"), "each true ending reaches its own selected student's classroom")
		check(cut._wake.clock.rotation.z < 0 and cut._wake.students.size() > 0, "a working clock and normally posed classmates share the afternoon classroom")
		cut.end(true)
		check(not cut.on and player.camera.current and world.visible, "skipping the reality scene restores the player camera and original world")
		cut.queue_free()
		await _frames(1)
	var dream := DreamWakeCut.new()
	stage.add_child(dream)
	dream.begin(player,ui,null,0,true,true)
	check(paused and not player.enabled and dream.camera.current, "dream wake holds the world clock and input while its local camera is active")
	dream.apply_frame(2.07)
	var tremor := dream.hands[0].position.x
	dream.apply_frame(2.16)
	check(dream.hands[0].visible and not is_equal_approx(tremor,dream.hands[0].position.x), "the last dream leaves a visible tremor")
	dream.finish()
	check(not paused and player.camera.current and not dream.on, "dream skip returns control through the normal completion callback")
	player.enabled = true
	var save_pose := player.capture_pose()
	var protection := SurvivalEffect.new()
	ui.add_child(protection)
	protection.begin("elixir",null,player.camera,true,null)
	protection._process(.25)
	check(not paused and player.enabled and player.capture_pose() == save_pose and protection.mouse_filter == Control.MOUSE_FILTER_IGNORE, "taking a protected hit leaves the clock, pose and inputs alone")
	ui.show_death_card("最后一声铃响了。","名单上又少了一个名字。","错过了点名。",PackedStringArray(),PackedStringArray(),"","patrol",true)
	var entry := {}
	for row: Dictionary in CampusData.archive().deaths:
		if row.id == "patrol": entry = row
	if not entry.is_empty(): check(ui._death_text.text.contains(entry.d) and ui._death_title.text == entry.n, "the personal account and heading come from the earned entry")
	check(ui._death_badge.visible and ui._death_review.text.contains("你可能错过的信号") and not ui._death_review.text.contains("提示　"), "the first death displays its omen and keeps repeat-only hints hidden")
	ui.hide_death()
	var card := RoutesModule.card("false_normal")
	ui.show_ending(card.title,card.tag,card.lines,"",PackedStringArray(),"","false_normal")
	check(ui._ending_text.visible_characters == 0 and not ui._ending_tag.text.contains("假"), "the false tag is withheld when the ending card opens")
	var full_duration := ui._ending_text.text.length()*.035
	ui._type_ending(full_duration+.1)
	check(ui._ending_text.visible_characters == ui._ending_text.text.length() and not ui._ending_tag.text.contains("假"), "the final line appears before the false tag")
	ui._type_ending(.5)
	check(ui._ending_tag.text.contains("假"), "the false tag appears after a half-second")
	ui.hide_ending()
	var historical := ArchiveStage.new()
	stage.add_child(historical)
	historical.on = true
	historical.ui = ui
	historical._paper_file = {"n":"旧版片段","d":"两张纸在同一处留下缺口。"}
	historical._done()
	check(ui.ending_panel.visible and ui._ending_menu.text == "返回档案馆" and historical.on, "the migrated fragment reaches a read-only ending card")
	ui._ending_menu.pressed.emit()
	check(not historical.on and not ui.ending_panel.visible, "leaving the old card returns to the archive without starting a run")
	var playback := ArchiveStage.new()
	stage.add_child(playback)
	var options := GameSettings.new(_test_path.get_base_dir().path_join("archive-comfort.json"))
	options.set_value("reduce_flash",1)
	options.set_value("shake",0)
	var maps: Array[WorldDefinition] = [load("res://content/worlds/campus/teach1.tres")]
	var error := playback.begin({"id":"end:false_normal","cut":"false_normal","stage":"teach1"},maps,ui,options,true,"xu")
	check(error.is_empty() and playback.cut is EndingCut and (playback.cut as EndingCut)._reduced and not playback.player.view_motion.shake_enabled, "archive playback applies its no-flash and no-shake settings to the film and camera")
	playback.cancel()
	stage.queue_free()
	await _frames(2)


func _check_four_stage_endings(stage: Node3D, world: CampusWorld, player: PlayerController, ui: GameUI) -> void:
	for id: String in ["knife","inception"]:
		var cut := EndingCut.new()
		stage.add_child(cut)
		var completed: Array[bool] = []
		cut.finished.connect(func(skipped: bool) -> void: completed.append(skipped))
		cut.begin(id,world,CampusData.campus(),player,ui,Callable(),{"card_backdrop":true})
		var seconds := 16 if id == "knife" else 20
		for i in seconds*20-1: cut.tick(.05)
		check(completed.is_empty() and cut.on and cut.cam.current and not world.visible, "the four-stage film keeps its local camera until its last frame: " + id)
		var last_angle := 0.0
		if id == "knife":
			check(cut._events.has("class_bell") and is_equal_approx(cut._knife.clock.rotation.z,-TAU*14.0/60.0), "the class bell precedes the closing backwards second")
		else:
			last_angle = cut._inception.top_d.rotation.y
		cut.tick(.051)
		cut.tick(.05)
		check(completed == [false] and not cut.on and player.camera.current and world.visible, "normal completion restores the world and camera exactly once: " + id)
		if id == "inception":
			var card := RoutesModule.card(id)
			ui.show_ending(card.title,card.tag,card.lines,"",PackedStringArray(),"",id)
			ui._start_card_top()
			var desk := ui._card_top
			var last := InceptionScene.frame(1)
			check(desk.top_b == null and is_equal_approx(ui._card_cam.fov,player.camera.fov) and ui._card_cam.position.distance_to(last["from"]) < .00001
				and absf(angle_difference(desk.top_d.rotation.y,last_angle)) < .00001,
				"the result card holds the last shot and continues the actual top without building unused stages")
			ui._type_ending(.25)
			check(absf(angle_difference(desk.top_d.rotation.y,last_angle+float(last["spin_d"])*.25)) < .00001,
				"the top continues at its last angular speed under the card")
			ui.hide_ending()
		cut.free()
