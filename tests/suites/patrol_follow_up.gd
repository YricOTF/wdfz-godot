extends "res://tests/support/test_suite.gd"

const ROOM := "teach1"


func _at() -> Vector2:
	return CampusGeometry.tile_center(CampusData.layout(ROOM), 30, 17)


func _near(watcher: PatrolModule, at: Vector2) -> void:
	watcher.reset()
	watcher._put(PatrolNav.point(ROOM, at.x + 36.0, at.y))
	watcher.pat.merge({"safety": 0.0, "afterBlink": 0.0, "near": true}, true)


func test_neutral_patrol() -> void:
	var watcher := CampusData.make_patrol()
	watcher.elevator = ElevatorModule.new(CampusData.rooms())
	var at := _at()
	var context := _pctx(ROOM, at, {"need_where": "自由", "viol": 0.0})
	_near(watcher, at)
	watcher.set_context(context)
	watcher.reveal_wireless()
	var events := _patrol_run(watcher, context, 1.5)
	check(watcher.pat.behavior == "investigate" and not watcher.pat.locked and watcher.red == 0.0
		and not events.any(func(e: Dictionary) -> bool: return e.kind in ["kill", "violation"]),
		"a wireless ping outside the chase rules is a static investigation")
	_near(watcher, at)
	watcher.pat.merge({"locked": true, "lock": 1.0, "behavior": "chase"}, true)
	watcher.restore(watcher.capture())
	check(not watcher.pat.locked and watcher.pat.behavior != "chase", "loading a lock with no witnessed point clears the false pursuit")

	for mode: String in ["easy", "hard", "haste", "quiet", "memory", "intercept", "teleport"]:
		watcher.reset()
		var rules := NightmarePatrol.new(CampusSpace.new(CampusData.rooms()))
		rules.teleport_chance = 1.0 if mode == "teleport" else 0.0
		rules.ability_chance = 1.0
		rules.haste_enabled = mode == "haste"
		rules.quiet_enabled = mode == "quiet"
		rules.memory_enabled = mode == "memory"
		rules.intercept_enabled = mode == "intercept"
		watcher.nightmare = rules
		var ctx := _pctx("dorm1", CampusGeometry.tile_center(CampusData.layout("dorm1"), 10, 5), {
			"need_where": "自由", "diff": "easy" if mode == "easy" else "hard",
			"unobserved": func(_p: Dictionary) -> bool: return true,
			"safe_landing": func(_p: Dictionary) -> bool: return true, "run_seed": 597,
		})
		watcher.set_context(ctx)
		var chase_ticks := 0
		var targets := {}
		for second in 600:
			ctx["active_seconds"] = float(second)
			watcher.tick(1.0)
			if watcher.pat.behavior == "chase" or watcher.pat.locked or watcher.red > 0.0:
				chase_ticks += 1
			targets[watcher.pat.room] = true
			watcher.take_events()
		check(chase_ticks == 0 and targets.size() >= 2 and watcher.pat.lastSeen == null,
			"ten minutes on the live campus route without a rule breach or sighting (%s)" % mode)


func _new_app(name: String) -> GameApp:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir().path_join("patrol-follow-up/" + name + "/slot.json"))
	app.settings = GameSettings.new(app.saves.side_path("settings.json"))
	root.add_child(app)
	await _frames(1)
	app.wuda_roll = func() -> float: return 1.0
	app.start_new_game("hard", "none")
	app._opening_done(false)
	await _until_started(app)
	app.set_physics_process(false)
	app.set_process(false)
	app.player.set_physics_process(false)
	await _frames(1)
	return app


func _verify_death(app: GameApp, message: String) -> void:
	var records := app._read_death_log()
	check(app.story().dead and app.story().death_source == "patrol"
		and DeathCG.resolve(app.story().death_source, app.story().death_fx) == "patrol", message + " uses the authored source")
	check(int(records.get("sources", {}).get("patrol", 0)) == 1
		and int(app.archive_flow.rules.state.count.get("patrol", 0)) == 1, message + " records exactly one death in the archive")
	if DisplayServer.get_name() != "headless":
		check(is_instance_valid(app._death_cg) and app._death_cg.fx == "patrol"
			and app._death_cg._skip_button != null, message + " opens the live scene and its skip control")


func test_solo_capture() -> void:
	var room := CampusData.layout(ROOM)
	var at := _at()
	for gift: bool in [false, true]:
		for has_knife: bool in [false, true]:
			var label := "solo-%s-%s" % [gift, has_knife]
			var app := await _new_app(label)
			app.school().day = 2
			app.school().tsec = 480.0
			if not gift and not has_knife:
				app._classmates_step(0.1)
				_near(app.patrol(), at)
				for second in 20:
					app._patrol_step(1.0, app.patrol(), app.school(), room, app.player.capture_pose())
				check(is_instance_valid(app._mates_nodes) and not app._mates_nodes.students_by_class.is_empty()
					and app.school().viol == 0.0 and not app.patrol().pat.locked and app.patrol().pat.lastSeen == null,
					"visible classroom NPCs never become patrol targets while the player is in their own seat")
			app._stand_up()
			app.wuda_kid().on = gift
			if has_knife: app.items().add("small_knife")
			app.player.restore_pose(_campus_pose(room, at, 0.0))
			_near(app.patrol(), at)
			for tick in 28:
				app._campus_step(0.1)
				if app.knife_flow.captured() or app.story().dead: break
			check(app.knife_flow.captured() == has_knife, label + " takes the correct capture path through the campus tick")
			if has_knife:
				var remaining := app.knife().cap.duplicate()
				app.pause_game()
				app._physics_process(1.5)
				check(same_json(remaining, app.knife().cap) and not app.story().dead, label + " retains the reaction window while paused")
				app.save_game(true)
				app.load_game()
				check(app.knife_flow.captured() and not app.player.enabled, label + " reloads the capture without restoring movement")
				app.resume_game()
				if gift:
					app.knife_flow.use("small_knife")
					app.knife_flow.use("small_knife")
					check(app.story().ended == "knife" and not app.story().dead and not app.items().has("small_knife"), "the real capture can be blocked and consumes the knife once")
					if DisplayServer.get_name() != "headless":
						check(is_instance_valid(app._protection_cue), "successful block opens the protection effect")
					app.load_game()
					check(app.knife_flow.captured() and not app.story().over(), "reloading the saved capture cancels its previous presentation")
				app._campus_step(app.wuda_kid().reaction_window_mul() + 0.01)
			_verify_death(app, label)
			app._death_step(0.61)
			if is_instance_valid(app._death_cg) and app._death_cg._skip_button != null: app._death_cg._skip_button.pressed.emit()
			else: app._finish_death()
			check(app.ui.death_panel.visible and app._death_phase == "card" and not app.saves.exists(), label + " completes at the death card")
			app.return_to_menu()
			app.queue_free()
			await _frames(1)


func _new_coop(label: String) -> CooperativeSimulation:
	var room := CooperativeRoom.new()
	room.difficulty = "hard"
	room.add_member("host", "房主", true)
	room.add_member("guest", "队友")
	for id: String in room.members: room.ready(id, true, "none")
	room.begin(label)
	for id: String in room.members: room.loaded(id)
	var sim := CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room, 47842)
	sim.calendar.day = 2
	sim.calendar.tsec = 480.0
	await _frames(2)
	return sim


func test_coop_capture() -> void:
	for gift: bool in [false, true]:
		for has_knife: bool in [false, true]:
			var label := "coop-%s-%s" % [gift, has_knife]
			var app := await _new_app(label)
			var sim := await _new_coop(label)
			var guest := sim.actor("guest")
			sim.travel(guest, ROOM, _campus_pose(CampusData.layout(ROOM), _at(), 0.0))
			guest.school().seated = false
			guest.wuda_kid().on = gift
			sim.actor("host").wuda_kid().on = gift
			if has_knife: guest.bag().add("small_knife")
			_near(sim.patrol.main, _at())
			if gift and has_knife:
				var knife := guest.feature(&"story.knife") as KnifeModule
				for i in 180:
					sim.tick(1.0 / 60.0)
					if knife.captured(): break
				check(knife.captured(), "the host starts the guest's capture window")
				var checkpoint := sim.capture()
				sim.room.pause("host", true)
				sim.tick(1.5)
				check(knife.captured() and same_json(knife.cap, checkpoint.actors.guest.session.modules["story.knife"].data.cap), "team pause freezes the active capture window")
				sim.room.pause("host", false)
				for i in 2:
					var used := sim.command("guest", {"epoch":sim.room.epoch, "scene":guest.scene_version, "seq":guest.command_sequence + 1,
						"action":"item", "item":"small_knife", "source":"bag"})
					check(used.get("ok", false), "the guest may reach the knife through the normal item command")
				check(not guest.fate().over() and not guest.bag().has("small_knife") and guest.events.any(func(e: Dictionary) -> bool:
					return e.kind == "protection" and e.get("by") == "knife"), "the host sends the personal protection effect without a death")
				sim.restore(checkpoint)
				check(knife.captured(), "host reload restores the pending capture")
			for tick in 180:
				sim.tick(1.0 / 60.0)
				if guest.fate().dead: break
			var deaths := guest.events.filter(func(e: Dictionary) -> bool: return e.kind == "death")
			check(deaths.size() == 1 and guest.fate().dead and not sim.actor("host").fate().over(), label + " catches only the guest and settles once")
			var saw_capture := guest.events.any(func(e: Dictionary) -> bool: return e.kind == "capture")
			check(saw_capture == has_knife and not guest.death_id.is_empty(), label + " publishes the expected reaction and a stable death ID")
			var lan := app.lan
			lan.set_physics_process(false)
			lan.network.room = sim.room
			lan.network.local_id = guest.id
			lan._epoch = sim.room.epoch
			lan._installed = true
			var state := sim.state_for(guest.id)
			lan._snapshot(state)
			_verify_death(app, label)
			if is_instance_valid(app._death_cg):
				app._death_cg.tick(0.61)
				app._death_cg._skip_button.pressed.emit()
			else: lan._finish_local_death()
			check(app.ui.death_panel.visible and lan._death_card_shown, label + " opens the guest's result after skip")
			lan._death_seen = false # Reload the same authoritative death.
			lan._snapshot(state)
			_verify_death(app, label + " replayed snapshot")
			app.return_to_menu()
			app.queue_free()
			sim.queue_free()
			await _frames(2)


func test_solo_transfer() -> void:
	var watcher := CampusData.make_patrol()
	watcher.reset()
	var origin: Dictionary = watcher.nav.nodes["out:northgate"]
	var known: Dictionary = watcher.nav.nodes["out:teach"]
	var actual: Dictionary = watcher.nav.nodes["out:dormN"]
	watcher._put(origin)
	watcher.pat.merge({"safety": 0.0, "warning": 0.0, "behavior": "investigate"}, true)
	var state: Dictionary = watcher.pat.nightmare
	state.sightings[NightmarePatrol.SELF] = known
	var report := {"kind": "san", "point": watcher.nav.nodes["out:admin"], "remaining": 50.0}
	watcher.use_sense(report)
	watcher.nightmare.teleport_chance = 0.0
	watcher.nightmare.transfer_chance = 1.0
	var visible_to_nobody := func(_p: Dictionary) -> bool: return true
	var ctx := _pctx("out", Vector2(actual.x, actual.y), {"diff": "hard", "need_where": "自由",
		"unobserved": visible_to_nobody, "run_seed": 417})
	for protected: Dictionary in [{"excused": true}, {"on_leave": true}, {"seated": true, "at_seat": true},
			{"diff": "easy"}, {"nightmare_paused": true}, {"scene": "portal_tunnel"}]:
		watcher.set_context(ctx.merged(protected, true))
		watcher._nightmare_step(6.0)
		check(watcher.pat.sense == report and not watcher.pat.locked, "protected slice keeps original clue: " + str(protected))
	watcher.set_context(ctx)
	watcher.pat.permanent = true
	watcher._nightmare_step(6.0)
	check(watcher.pat.sense == report and state.transferred == "", "an already permanent pursuit cannot change target")
	watcher.pat.permanent = false
	check(watcher.transfer_point(NightmarePatrol.SELF, origin).is_empty(), "a near live position vetoes a distant cached sighting")
	watcher._nightmare_step(5.0)
	check(watcher.pat.behavior == "search" and watcher.pat.lastSeen == known and watcher.pat.sense == null
		and not watcher.pat.locked and state.transferred == NightmarePatrol.SELF,
		"solo transfer abandons the static clue for the frozen sighting without creating a lock")
	check(watcher.take_events().any(func(e: Dictionary) -> bool: return e.get("cue") == "transfer_to"), "solo transfer publishes its warning once")

	var saved: Dictionary = JSON.parse_string(JSON.stringify(watcher.capture()))
	var restored := CampusData.make_patrol()
	restored.reset()
	restored.restore(saved)
	var after: Dictionary = restored.pat.nightmare
	check(after.rng == state.rng and after.sequence == state.sequence and restored.transfer_point(NightmarePatrol.SELF, actual).is_empty(),
		"checkpoint preserves the chosen sighting, next draw and transfer cooldown")
	restored.nightmare.advance(after, 59.99, 417, true, true)
	check(restored.transfer_point(NightmarePatrol.SELF, actual).is_empty(), "same student is ineligible until 60 seconds")
	restored.nightmare.advance(after, .01, 417, true, true)
	check(restored.transfer_point(NightmarePatrol.SELF, actual) == known, "the same student can be considered after 60 seconds")
	var fate := StoryModule.new()
	fate.diff = "hard"
	fate.kill("caught", "grip", "patrol", {"day": 2, "retargeted": true})
	check(fate.cause().contains("它换了人") and fate.log_death({},2,"out").last.back().retargeted,
		"the death card and history explain a transfer that ended in a real catch")


func test_coop_transfer() -> void:
	var sim := await _new_coop("coop-transfer")
	var patrol := sim.patrol
	var n := patrol.main.nav
	var origin: Dictionary = n.nodes["out:northgate"]
	var known: Dictionary = n.nodes["out:teach"]
	var context := {}
	for a: CooperativeActor in sim.active_actors():
		var point: Dictionary = n.nodes["out:admin"] if a.id == "host" else n.nodes["out:dormN"]
		a.wuda_kid().on = false
		a.school().seated = false
		sim.travel(a, "out", {"position": [float(point.x) * CampusGeometry.U2M, point.fy, float(point.y) * CampusGeometry.U2M], "yaw": 0.0, "pitch": 0.0})
		context[a.id] = CooperativeContext.patrol(a).merged({"night": true, "seated": false, "on_leave": false, "excused": false}, true)
	patrol.main._put(origin)
	patrol.main.nightmare.teleport_chance = 0.0
	patrol.main.nightmare.transfer_chance = 1.0
	var state: Dictionary = patrol.main.pat.nightmare
	state.merge({"unseen": 1.0, "elapsed": 4.99, "sightings": {"guest": known}}, true)
	patrol.target = "host"
	var previous := patrol.main.pat
	previous.merge({"behavior": "chase", "locked": true, "near": false, "lock": 1.0, "safety": 0.0, "warning": 0.0,
		"lastSeen": n.nodes["out:admin"]}, true)
	var cues := patrol.step(.02, sim.actors, context, sim.room.members, {"diff":"hard", "run_seed":417,
		"unobserved": func(_p: Dictionary) -> bool: return true})
	check(patrol.target == "guest" and not previous.locked and previous.behavior == "search" and previous.lastSeen == known,
		"host transfers from an actual pursuit to the guest's frozen sighting")
	check(not sim.actor("host").watcher().pat.locked and sim.actor("host").watcher().red == 0.0,
		"old target immediately loses lock and red chase effects")
	for e: Dictionary in cues:
		if e.kind == "patrol_cue": sim._relay_patrol_cue(e)
	for id: String in ["host", "guest"]:
		var personal := sim.actor(id).events.filter(func(e: Dictionary) -> bool: return e.kind == "patrol_cue")
		check(personal.size() == 1 and personal[0].cue == ("transfer_away" if id == "host" else "transfer_to") and not personal[0].has("recipient"),
			"the transfer cue is sent only to the appropriate participant " + id)
		check(sim.actor(id).watcher().pat.nightmare.sightings.is_empty(), "replicas never receive the transfer candidates")
	var save: Dictionary = JSON.parse_string(JSON.stringify(sim.capture()))
	sim.restore(save)
	check(sim.patrol.target == "guest" and sim.patrol.main.pat.nightmare.transferred == "guest"
		and sim.patrol.main.pat.nightmare.sightings.guest == known, "co-op reload restores the transfer and its last-known point")
	sim.queue_free()
	await _frames(2)
