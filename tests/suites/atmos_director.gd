extends "res://tests/support/test_suite.gd"
## Internal T-A1–T-A7. The clock exclusions are intentionally absent from player-facing notes.
const LOCATION := "teach1"

func _ctx(surface: int = AtmosDirector.WORLD) -> Dictionary:
	var point := CampusGeometry.tile_center(CampusData.layout(LOCATION), 18, 18)
	return {"scene": LOCATION, "x": point.x, "y": point.y, "ang": 0.0, "tsec": 550.0,
		"day": 1, "diff": "easy", "san": 24.0, "surface": surface, "watcher_at": point + Vector2(90, 0)}


func _budget(surface: int = AtmosDirector.WORLD) -> DreadModule:
	var d := DreadModule.new(CampusData.rooms())
	d.set_context(_ctx(surface))
	d.director.rng.seed = 747
	d.t = 61.0
	d.director.grace = 0.0
	d.director.age = 61.0
	return d


func _later(d: DreadModule, seconds: float) -> void:
	d.t += seconds
	d.director.age += seconds


func test_budget() -> void:
	var d := _budget()
	var c := _ctx()
	for kind: String in AtmosDirector.COOLDOWN:
		c.blocked = true
		check(d.director.offer(kind, d, c).is_empty(), "no %s while occupied" % kind)
	c.blocked = false
	c.safe = true
	for kind: String in AtmosDirector.STRONG:
		check(d.director.offer(kind, d, c).is_empty(), "strong %s yields at a safe point" % kind)
	c.safe = false
	check(not d.director.offer("F1", d, c).is_empty() and not d.allow(2) and not d.allow(1), "flash consumes the original shared budget")
	_later(d, 46.0)
	check(d.director.offer("F3", d, c).is_empty(), "room strong gap survives the global gap")
	_later(d, 80.0)
	check(not d.director.offer("F3", d, c).is_empty() and d.director.offer("F1", d, c).is_empty(), "rush may fire, the regional flash cannot")
	_later(d, 465.0)
	check(d.director.offer("F1", d, c).is_empty(), "same-area flash unavailable at 591 seconds")
	_later(d, 10.0)
	check(not d.director.offer("F1", d, c).is_empty(), "same-area flash returns after ten minutes")
	var photo := d.capture()
	var restored := DreadModule.new(CampusData.rooms())
	restored.restore(photo)
	restored.set_context(c)
	check(restored.validate(photo).is_empty() and not restored.allow(2), "shared budget and director validate after a save")
	for i in 29:
		restored.advance_pressure(1.0)
		check(restored.director.tick(1.0, restored, c).is_empty(), "load grace second %d" % (i + 1))
	check(restored.validate({"visits": {}}).is_empty(), "older saves start with fresh quotas")
	var spoiled := photo.duplicate(true)
	spoiled.director.maps = 4
	check(not restored.validate(spoiled).is_empty(), "quota in a malformed save is rejected")
	check(is_equal_approx(AtmosDirector.frequency(100., true, 1.), AtmosDirector.frequency(100., false, 1.) * 1.5)
		and AtmosDirector.frequency(5., false, 1.) > AtmosDirector.frequency(95., false, 1.), "both difficulty and SAN adjust density")
	var laugh := _budget()
	var decoys := 0
	var aligned := true
	for i in 1000:
		var e := laugh.director.offer("F2", laugh, c)
		var dx := float(e.x) - float(c.x)
		if e.decoy:
			decoys += 1
			aligned = aligned and dx < 0.0
		else: aligned = aligned and dx > 0.0
		_later(laugh, 65.0)
	check(aligned and decoys >= 255 and decoys <= 345, "30%% of 1000 seeded laughs misdirect (%d)" % decoys)
	var disconnected := _ctx()
	disconnected.watcher_at = null
	var missing_truths := 0
	var missing_decoys := 0
	for i in 32:
		var cue := laugh.director.offer("F2", laugh, disconnected)
		if not cue.is_empty():
			if cue.decoy: missing_decoys += 1
			else: missing_truths += 1
		_later(laugh, 65.)
	check(missing_decoys > 0 and missing_truths == 0, "only deliberate decoys sound when the patrol has no bearing from this room")
	var low := _budget()
	check(not low.director.offer("F8", low, c).is_empty(), "low SAN can reveal a classmate along a real corridor")
	c.san = 85.
	_later(low, 150.)
	check(low.director.offer("F8", low, c).is_empty(), "high SAN excludes the classmate")


func test_surfaces() -> void:
	var d := _budget(AtmosDirector.PHONE)
	var c := _ctx(AtmosDirector.PHONE)
	for exact: float in [SchoolClock.SLOW_T0, SchoolClock.SLOW_T0 + 14.0 / 60.0, SchoolClock.SLOW_T1]:
		for delta: float in [-5.0, 0.0, 5.0]:
			c.tsec = exact + delta
			check(d.director.offer("F4", d, c).is_empty(), "protected clock interval")
	c.tsec = 800.0
	for i in 2:
		check(not d.director.offer("F4", d, c).is_empty(), "daily clock %d" % i)
		_later(d, 91.0)
	check(d.director.offer("F4", d, c).is_empty(), "clock daily ceiling")
	c.day += 1
	check(not d.director.offer("F4", d, c).is_empty(), "next day has its own allowance")
	c.surface = AtmosDirector.MAP
	for i in 3:
		_later(d, 90.0)
		check(not d.director.offer("F5", d, c).is_empty(), "map allowance %d" % i)
	_later(d, 90.0)
	check(d.director.offer("F5", d, c).is_empty(), "run map ceiling")
	var restored := _budget()
	restored.restore(d.capture())
	check(restored.director.clock_count == 1 and restored.director.map_count == 3, "load carries both display quotas")
	var peak := 0
	var prior := -1.0
	var falling := false
	var bounded := true
	for ms in 861:
		var k := AtmosPresentation.light_envelope(ms / 1000.0, false)
		if k == 1.0: peak += 1
		if k < prior: falling = true
		if falling and k > prior: bounded = false
		bounded = bounded and k >= 0.0 and k <= 1.0 and AtmosPresentation.light_envelope(ms / 1000.0, true) <= 0.0
		prior = k
	check(bounded and peak == 1, "single 60 ms peak, 800 ms decay, reduced curve never brightens")
	check(is_zero_approx(AtmosPresentation.light_envelope(.3, true)), "reduced vignette completes at 300 ms")
	var h := HorrorStats.new()
	h.atmos_started("F2", "in:teach1", true)
	h.observe_atmos(.1, 0.0, true, false)
	h.observe_atmos(.2, PI, false, false)
	h.observe_atmos(1.1, PI, false, true)
	h.atmos_started("F6", "in:lab1", false)
	var rows: Array = h.report().atmosphere
	check(rows[0].area == "in:teach1" and rows[0].reactions == {"stopped":true,"stayed":true,"lookedBack":true,"hid":true}, "actual stop, dwell, turn and hide reactions")
	check(rows[0].interval == null and is_equal_approx(rows[1].interval, 1.4), "successive events carry an interval")


func test_signal_budget() -> void:
	var d := _budget()
	var c := _ctx()
	var first := d.director.offer("F9", d, c)
	check(not first.is_empty() and float(first.get("seconds", 0)) >= .30 and float(first.get("seconds", 2)) <= 1.20
		and d.history.back().strength == 1, "signal breakup is one short event in the weak budget")
	_later(d, 179.99)
	check(d.director.offer("F9", d, c).is_empty(), "the same room keeps its three-minute signal cooldown")
	var fresh := _budget()
	fresh.restore(d.capture())
	check(is_equal_approx(fresh.director.grace, 30.0) and fresh.director.offer("F9", fresh, c).is_empty(), "save restores area cooldown and blocks new effects for thirty seconds")
	fresh.advance_pressure(30.0)
	fresh.director.tick(30.0, fresh, c.merged({"blocked": true}, true))
	check(not fresh.director.offer("F9", fresh, c).is_empty(), "signal breakup may return after three minutes")
	var nearby := _budget()
	nearby.director.offer("F9", nearby, c)
	_later(nearby, 90.0)
	var other := c.merged({"scene": "lab1"}, true)
	nearby.set_context(other)
	check(not nearby.director.offer("F9", nearby, other).is_empty(), "the three-minute timer belongs to the affected region")
	for surface: int in [AtmosDirector.PHONE, AtmosDirector.MAP, AtmosDirector.BLOCKED]:
		_later(nearby, 200)
		check(nearby.director.offer("F9", nearby, c.merged({"surface":surface}, true)).is_empty(), "signal breakup stays below the world-facing UI")


func test_live() -> void:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir().path_join("atmos-live.json"))
	app.settings = GameSettings.new(_test_path.get_base_dir().path_join("atmos-settings.json"))
	root.add_child(app)
	await _frames(2)
	app.start_new_game("easy","tech")
	await _until_started(app)
	app._stand_up()
	app.player.restore_pose(_campus_pose(CampusData.layout(LOCATION), Vector2(_ctx().x, _ctx().y), 0.0))
	app.set_physics_process(false)
	await _frames(2)
	var c := _ctx()
	var fx := app.atmosphere_view
	var cam := app.player.camera
	var before := app.player.capture_pose()
	app.school().tsec = 550.0
	var san := app.school().san
	var viol := app.school().viol
	var time := app.school().tsec
	var real_period := SchoolClock.period_at(time)
	var d := _budget()
	var cue := d.director.offer("F2", d, c)
	for level in 3:
		app.ui.apply_hint_scale(GameSettings.SUB_MULT[level])
		fx.show_event(app, cue)
		check(fx.event.get("id") == "F2" and app.audio.played.has("distant.giggle"), "app plays spatial laugh")
		check((not is_instance_valid(app.ui._sound_caption) or not app.ui._sound_caption.visible) if level == 0 else
			(app.ui._sound_caption.visible and app.ui._sound_caption.text.begins_with("（笑声，")
			and app.ui._sound_caption.get_theme_font_size("font_size") == (25 if level == 2 else 21)
			and app.ui._sound_caption.get_theme_stylebox("normal") is StyleBoxEmpty), "outlined caption at size %d" % level)
		fx.clear(app)
	check(app.investigation().list("听到笑声不一定有危险").found == 1, "directional laugh enters searchable notebook")
	for reduced in 2:
		app.settings.set_value("reduce_flash", reduced)
		_later(d, 620.)
		fx.show_event(app, d.director.offer("F1", d, c))
		fx.step(app, .06)
		var gain := float(app.ui.scene_post()._parameters.get("atmos_light",0.0))
		check(gain < 0.0 if reduced else is_equal_approx(gain, 1.0), "reduced flash dims / normal flash peaks")
		check(app.ui._sound_caption.text == "（炸响）", "readable impact caption")
		fx.step(app, 1.0)
	for shake in 2:
		app.settings.set_value("shake", shake)
		app.settings.set_value("distortion", 2 * shake)
		_later(d, 151.)
		fx.show_event(app, d.director.offer("F3", d, c))
		fx.step(app,.55)
		check((absf(cam.h_offset) + absf(cam.v_offset) > 0.0) == (shake == 1), "rush obeys shake %d" % shake)
		fx.step(app, .11)
		if is_instance_valid(fx.shape):
			var gap := Vector2(fx.shape.global_position.x - cam.global_position.x, fx.shape.global_position.z - cam.global_position.z).length()
			check(is_equal_approx(gap, 2.0) and fx._smoke.visible and fx.shape.find_children("*","CollisionObject3D").is_empty(), "rush stops two metres away and dissolves")
		check((float(app.ui.scene_post()._parameters.get("atmos_ripple",0)) > 0.0) == (shake == 1), "distortion switch")
		fx.step(app,.5)
		check(is_zero_approx(cam.h_offset) and is_zero_approx(cam.v_offset), "camera exactly restored")
	_later(d, 150.)
	fx.show_event(app, d.director.offer("F7", d, c))
	check(is_instance_valid(fx.shape) and float(fx.event.seconds) >= .2 and float(fx.event.seconds) <= .3, "peripheral figure only for a quarter second")
	fx.step(app,.31)
	check(not is_instance_valid(fx.shape), "peripheral figure removed")
	_later(d, 150.)
	fx.show_event(app, d.director.offer("F8", d, c))
	check(fx._model is StudentAvatar, "familiar schoolmate uses the actual cast")
	fx.clear(app)
	_later(d, 90.)
	fx.show_event(app, d.director.offer("F6", d, c))
	fx.step(app,.3)
	var ear := AudioServer.get_bus_index("AtmosWorld")
	check(AudioServer.get_bus_volume_db(ear) < -8.0 and AudioServer.is_bus_effect_enabled(ear, 0) and app.ui._sound_caption.text == "（耳鸣）", "ring ducks and filters world audio")
	fx.step(app, 4.)
	check(is_zero_approx(AudioServer.get_bus_volume_db(ear)) and not AudioServer.is_bus_effect_enabled(ear,0), "all audio restored after ear pressure")
	app._open_phone()
	c.surface = AtmosDirector.PHONE
	_later(d, 100.)
	var clock := d.director.offer("F4",d,c)
	clock.mode = 2
	clock.shift = 13
	fx.show_event(app, clock)
	check(app._phone_panel.status.text.begins_with(SchoolClock.fmt_clock(time + 13.0)), "only handset clock jumps %s, actual %s, surface %s, allowed %s, event %s" % [app._phone_panel.status.text, time, app._atmos_surface(), app._atmos_permits(clock),fx.event])
	fx.step(app, 4.)
	check(app._phone_panel.status.text.begins_with(SchoolClock.fmt_clock(time)), "handset returns to actual time")
	fx.show_event(app, clock)
	app.school().tsec = SchoolClock.SLOW_T0
	fx.step(app, .1)
	check(fx.event.is_empty() and app._phone_panel.status.text.begins_with(SchoolClock.fmt_clock(SchoolClock.SLOW_T0)), "crossing a protected window immediately restores handset")
	app.school().tsec = time
	app._close_phone()
	check(app.school().tsec == time and SchoolClock.period_at(time) == real_period, "timetable reads actual minutes")
	c.surface = AtmosDirector.MAP
	for view_id: String in [LOCATION,"campus"]:
		app._show_map(view_id)
		var paint := app.ui.map_view
		var ink := paint.player_pixel()
		_later(d, 100.)
		var map := d.director.offer("F5",d,c)
		fx.show_event(app, map)
		check(ink.is_finite() and not paint.displayed_player_pixel().is_equal_approx(ink) and paint.player_pixel() == ink, "drawn map ink alone shifts on " + view_id)
		fx.step(app, 4.)
		check(paint.displayed_player_pixel() == ink, "map ink returns before four seconds")
		app.ui.map_panel.hide()
		app._close_document()
	check(app.player.capture_pose() == before and app.school().san == san and app.school().viol == viol and app.school().tsec == time, "all eight effects leave player and rules intact")
	var sample := {"id":"F7", "scene":LOCATION}
	app.player.hiding = true
	check(not app._atmos_permits(sample), "locker cuts off an effect immediately")
	app.player.hiding = false
	var watcher := app.patrol()
	watcher.set_context(app._patrol_context(CampusData.layout(LOCATION), before))
	watcher.pat.merge({"locked": true, "lastSeen": watcher.player_point(), "behavior": "chase", "safety": 0.0}, true)
	check(not app._atmos_permits(sample), "chase remains blocked even after breaking sight around a corner")
	watcher.clear_chase()
	app.anomaly().an.active = true
	check(not app._atmos_permits(sample), "active anomaly blocks cues")
	app.anomaly().an.active = false
	app.school().inspection.current = {"room": LOCATION}
	check(not app._atmos_permits(sample), "inspection blocks cues")
	app.school().inspection.current = {}
	app.ui.show_choice("校内来电", ["接听", "挂断"])
	check(not app._atmos_permits(sample), "choice modal blocks cues")
	app.ui.hide_choice()
	app.exam_flow._cut = true
	check(not app._atmos_permits(sample), "clinical and tutorial cutscene exclusion")
	app.exam_flow._cut = false
	app._drive_view = CarChaseView.new()
	app.add_child(app._drive_view)
	app.garage().chase = {}
	check(not app._atmos_permits(sample), "driver excluded")
	app._drive_view.free()
	app._drive_view = null
	app.garage().chase = null
	for world: String in CampusSpace.SEPARATE + ElevatorModule.RIDE_ROOMS:
		app.session.world_id = world
		check(app._atmos_blocked(), "separate or lift " + world)
	app.session.world_id = LOCATION
	var signal_budget := _budget()
	var signal_event := signal_budget.director.offer("F9", signal_budget, _ctx())
	app.settings.values["distortion"] = 0
	fx.show_event(app, signal_event)
	fx.step(app, .16)
	check(fx.event.get("id") == "F9" and app.audio.played.has("world.crackle") and app.playtest.horror.atmosphere.back().kind == "F9", "real scene presents one local sound and records the signal event")
	check(is_instance_valid(app.ui._sound_caption) and app.ui._sound_caption.text == "（电流声）", "the sound subtitle uses its own UI layer")
	app.audio._next_drip = 0.0
	app.audio._ambient(0.01, {}, false, 0.0, false, "leak", 0.0, false, false)
	check(app.audio.played.has("world.drip") and app.ui._sound_caption.text == "（天花板滴水）",
		"the ceiling subtitle follows the actual drip sound")
	check(is_instance_valid(app.ui.scene_post()._signal_overlay) and app.ui.scene_post()._signal_overlay.visible, "no-distortion setting routes signal breakup to narrow edge noise")
	fx.step(app, 1.3)
	check(fx.event.is_empty() and not app.ui.scene_post()._signal_overlay.visible, "all overlay state is cleared when the event ends")
	app.return_to_menu()
	app.queue_free()
	await _frames(2)


func test_cooperative() -> void:
	var room := CooperativeRoom.new()
	room.add_member("a", "甲", true)
	room.add_member("b", "乙")
	room.ready("a", true, "tech")
	room.ready("b", true, "none")
	room.begin("atmos")
	room.loaded("a")
	room.loaded("b")
	var sim := CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room, 302)
	var a := sim.actor("a")
	var b := sim.actor("b")
	for member: CooperativeActor in [a,b]:
		member.entrance_exam().phase = "done"
	a.school().stand_up()
	a.school().tsec = 550.0
	var pa := _campus_pose(CampusData.layout(LOCATION), Vector2(_ctx().x,_ctx().y),0.0)
	sim.travel(a, LOCATION, pa)
	var frames := [[0,0,0,0,false,false,{}]]
	var wire := {"epoch":room.epoch,"seq":1,"scene":a.scene_version,"frames":frames,"surface":AtmosDirector.PHONE,"phone":true}
	sim.input("a",wire)
	check(a.atmos_surface == AtmosDirector.PHONE and b.atmos_surface == AtmosDirector.BLOCKED, "authority accepts only the member's reported visible surface")
	var d := a.feature(&"story.dread") as DreadModule
	d.t = 61.
	d.director.grace = 0.0
	d.director.next_roll = 0.0
	sim.gameplay._atmosphere(a, CooperativeContext.base(a), .1)
	var sent := a.events.filter(func(e: Dictionary) -> bool: return e.kind=="atmosphere")
	check(sent.size() == 1 and sent[0].id == "F4" and d.director.clock_count == 1, "host dispatches and charges a phone illusion to its viewer %s, blocked %s, tsec %s, events %s" % [a.atmos_surface,d._c.blocked,d._c.tsec,sent])
	check(not b.events.any(func(e: Dictionary) -> bool: return e.kind == "atmosphere"), "other member receives no personal picture")
	var stored := a.capture()
	a.restore(stored)
	check(d.director.clock_count == 1 and d.director.grace == 30., "cooperative actor restores quota and load grace")
	wire.seq = 2
	wire.phone = false
	sim.input("a",wire)
	check(a.atmos_surface == AtmosDirector.BLOCKED, "closed phone rejects stale handset mention")
	a.atmos_surface = AtmosDirector.WORLD
	d.director.grace = 0.0
	var signal_found := false
	for attempt in 35:
		_later(d, 190.0)
		d.director.next_roll = 0.0
		sim.gameplay._atmosphere(a, CooperativeContext.base(a), .1)
		if a.events.any(func(e: Dictionary) -> bool: return e.kind == "atmosphere" and e.id == "F9"):
			signal_found = true
			break
	check(signal_found and not b.events.any(func(e: Dictionary) -> bool: return e.kind == "atmosphere"), "host sends the scheduled F9 to its viewer only")
	sim.queue_free()
	await _frames(2)


func test_signal_pixels() -> void:
	if DisplayServer.get_name() == "headless": return
	var view := SubViewport.new()
	view.size = Vector2i(240, 160)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var wall := ColorRect.new()
	wall.size = Vector2(view.size)
	wall.color = Color("66817d")
	view.add_child(wall)
	for i in 8:
		var panel := ColorRect.new()
		panel.position = Vector2(i * 30, 0)
		panel.size = Vector2(14, 160)
		panel.color = Color("52605f")
		wall.add_child(panel)
	var post := ScenePost.new(false)
	post.render_options = {"post_detail": 2}
	view.add_child(post)
	post.parameter("grain", 0.0)
	var hud := ColorRect.new()
	hud.position = Vector2(99, 42)
	hud.size = Vector2(45, 70)
	hud.color = Color("e7dfbf")
	view.add_child(hud)
	await RenderingServer.frame_post_draw
	var rest := view.get_texture().get_image()
	for options: Array in [[true, true, 2], [true, false, 2], [true, true, 0], [false, false, 2]]:
		post.render_options["post_detail"] = options[2]
		post.signal_disturbance(1.0, 1.0, options[0], options[1])
		await RenderingServer.frame_post_draw
		var actual := view.get_texture().get_image()
		var changed := 0
		var brighter := 0
		var changed_middle := 0
		for y in range(0, view.size.y, 2):
			for x in range(0, view.size.x, 2):
				var a := actual.get_pixel(x,y)
				var b := rest.get_pixel(x,y)
				if a.get_luminance() > b.get_luminance() + .004: brighter += 1
				if a != b:
					changed += 1
					if x >= 5 and x < view.size.x - 5: changed_middle += 1
		check(changed > 0 and brighter == 0, "signal reads as disturbance without a brighter frame " + str(options))
		check(actual.get_pixel(120, 56) == rest.get_pixel(120, 56), "HUD pixels sit above every signal mode")
		if not options[0]: check(changed_middle == 0, "disabled distortion leaves every central pixel intact")
	post.signal_disturbance(0.0, 0.0, false, false)
	await RenderingServer.frame_post_draw
	check(view.get_texture().get_image().get_data() == rest.get_data(), "clearing the event restores the original image")
	view.queue_free()
	await _frames(2)
