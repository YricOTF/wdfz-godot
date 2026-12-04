extends "res://tests/support/test_suite.gd"


func test_observation() -> void:
	var eye := PatrolObservation.view(Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0)), Vector2(deg_to_rad(45.0), deg_to_rad(38.0)), 10)
	var rear := PatrolObservation.view(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 1.5, 0)), Vector2(deg_to_rad(35.0), deg_to_rad(32.0)), 10)
	var blocked := func(_from: Vector3, _to: Vector3) -> bool: return true
	var behind := Vector3(0, 0, 9)
	check(PatrolObservation.hidden(behind, [eye], blocked), "outside view and all three heights occluded")
	check(not PatrolObservation.hidden(behind, [eye, rear], blocked), "another player or rear-view camera vetoes the decision")
	check(not PatrolObservation.hidden(Vector3(10.5, 0, -10), [eye], blocked), "horizontal margin protects the camera edge")
	check(not PatrolObservation.hidden(behind, [], blocked), "missing observers cannot authorize a blink")
	for height: float in PatrolObservation.SAMPLES:
		var open_height := func(_from: Vector3, to: Vector3) -> bool: return not is_equal_approx(to.y, height)
		check(not PatrolObservation.hidden(behind, [eye], open_height), "one uncovered sample suffices at height %s" % height)
	var rules := NightmarePatrol.new()
	rules.teleport_chance = 0
	rules.ability_chance = 1
	rules.haste_enabled = false
	rules.intercept_enabled = false
	rules.memory_enabled = false
	var state := NightmarePatrol.fresh()
	for i in 59: rules.advance(state, 0.1, 312, true, false)
	check(state["sequence"] == 0 and is_equal_approx(float(state["unseen"]), 1.0), "continuous one-second delay precedes the five-second beat")
	check(rules.advance(state, 0.1, 312, true, false) == "quiet" and state["sequence"] == 1, "only the enabled ability can be drawn")
	var breaths := 0
	for i in 120:
		if rules.advance(state, 0.1, 312, true, false) == "breath": breaths += 1
	check(breaths == 2 and state["ability"] == "quiet", "quiet breaths recur every six seconds")
	rules.advance(state, 0.016, 312, false, false)
	check(state["ability"] == "" and state["unseen"] == 0.0, "a single observation cancels an ability immediately")


func test_sequence() -> void:
	var rules := NightmarePatrol.new()
	var state := NightmarePatrol.fresh()
	check(NightmarePatrol.seed_number(CampusTerminal.base36(84516)) == 84516, "solo base-36 and host integer seeds produce the same decision stream")
	var teleports := 0
	var abilities := 0
	for i in 10000:
		var value := rules.draw(state, 84516)
		if value == "teleport": teleports += 1
		elif value in NightmarePatrol.ABILITIES: abilities += 1
	check(teleports in range(430, 571) and abilities in range(900, 1101), "10000 exclusive decisions: %d teleports, %d abilities" % [teleports, abilities])
	var patrol := CampusData.make_patrol()
	var tuned := CampusData.NIGHTMARE_TUNING.duplicate() as NightmarePatrolConfig
	tuned.cadence = 8.0
	tuned.quiet_enabled = false
	var custom_rules := tuned.make_rules(null)
	check(custom_rules.cadence == 8.0 and "quiet" not in custom_rules.enabled(), "the tuning resource configures cadence and individual abilities")
	check(patrol.nightmare.cadence == 5.0 and patrol.nightmare.enabled().is_empty() and patrol.nightmare.transfer_chance == .10, "the authored rules default to transfer, with all optional abilities off")
	var decisions := NightmarePatrol.fresh()
	var draws := {"teleport": 0, "transfer": 0, "": 0}
	for i in 10000:
		var outcome := patrol.nightmare.draw(decisions, 84516)
		draws[outcome] = int(draws.get(outcome, 0)) + 1
	check(draws.size() == 3 and draws["teleport"] in range(430, 571) and draws["transfer"] in range(900, 1101),
		"10,000 authored draws use mutually exclusive 5%% teleport and 10%% transfer: %s" % str(draws))
	patrol.reset()
	patrol.pat["nightmare"] = state
	state["elapsed"] = 4.9
	state["unseen"] = 1.0
	state["ability"] = "quiet"
	state["remaining"] = 14.2
	state["cooldown"] = 21.2
	var saved: Dictionary = JSON.parse_string(JSON.stringify(patrol.capture()))
	check(patrol.validate(saved).is_empty(), "JSON round-trip accepts full RNG, cadence and cooldown state")
	var copy := CampusData.make_patrol()
	copy.nightmare.quiet_enabled = true
	copy.reset()
	copy.restore(saved)
	var replay: Dictionary = copy.pat["nightmare"]
	check(replay["rng"] == state["rng"] and replay["ability"] == state["ability"] and float(replay["cooldown"]) == float(state["cooldown"]), "64-bit RNG and cooldown survive a reload")
	var identical := true
	for i in 1200:
		if rules.advance(state, 0.1, 84516, true, false) != rules.advance(replay, 0.1, 19, true, false): identical = false
	check(identical and state["rng"] == replay["rng"] and state["sequence"] == replay["sequence"], "reloading just before a draw cannot reroll an ability or teleport")
	saved["pat"].erase("nightmare")
	check(copy.validate(saved).is_empty(), "pre-enhancement saves pass validation")
	copy.restore(saved)
	check(copy.pat["nightmare"] == NightmarePatrol.fresh(), "missing optional state starts with normal grace and an empty slot")


func _nav() -> PatrolNav:
	var bits := PackedByteArray()
	bits.resize(128 * 128 / 8)
	# A solid cell and a short wall make a geometric line differ from a walkable route.
	for row in range(30, 57):
		var index := row * 128 + 70
		bits[index >> 3] |= 1 << (index & 7)
	var grid := {"W":128,"H":128,"step":9.0,"ox":0,"oy":0,"bits":Marshalls.raw_to_base64(bits)}
	return PatrolNav.new({"geometry":{"out":grid,"other":grid}})


func test_navigation() -> void:
	var nav := _nav()
	var rules := NightmarePatrol.new()
	var target := nav.cell_world("out", 63, 63)
	var origin := nav.cell_world("out", 10, 63)
	var offset := nav.cell_world("out", 63, 116)
	var d := nav.length(nav.path(target, origin))
	var hidden := func(_p: Dictionary) -> bool: return true
	var forward := Vector2.DOWN
	check(rules.valid_chase_destination(nav, origin, target, offset, d, Vector2.UP, [], hidden), "a sideways destination keeps exactly the same walkable distance")
	check(not rules.valid_chase_destination(nav, origin, target, offset, d, forward, [], hidden), "do not land ahead in the first sixty metres")
	check(not rules.valid_chase_destination(nav, origin, target, offset, d, Vector2.ZERO, [NightmarePatrol.xy(offset)], hidden), "locker/elevator/dorm thresholds have a ten-metre guard")
	check(not rules.valid_chase_destination(nav, origin, target, offset, d, Vector2.ZERO, [], func(_p: Dictionary) -> bool: return false), "a watched destination is forbidden")
	var entrance: Array = rules.places(nav, "out")["exits"]
	entrance.append(NightmarePatrol.xy(offset))
	check(not rules.valid_chase_destination(nav, origin, target, offset, d, Vector2.ZERO, [], hidden), "do not block the only doorway")
	entrance.clear()
	var module := PatrolModule.new(nav)
	module.reset()
	module._put(origin)
	module.pat["locked"] = true
	module.pat["lastSeen"] = target.duplicate()
	module.pat["behavior"] = "chase"
	module.pat["blinkCD"] = 0.0
	module.pat["nightmare"]["rng"] = "1234567"
	module.set_context({"scene":"out", "x":target["x"], "y":target["y"], "diff":"hard", "safe_landing":hidden})
	check(module._nightmare_blink(target, true) and module.pat["locked"] and not module.take_events().is_empty(), "committed blink preserves chase and emits an origin cue")
	check(not module._nightmare_blink(target, true) and module.pat["blinkCD"] == 30.0, "enhanced and ordinary travel share the lockout")
	var near := nav.cell_world("out", 63, 115)
	check(not rules.valid_chase_destination(nav, origin, target, near, d, Vector2.ZERO, [], hidden), "even a one-metre shortcut is rejected")
	var wrong := offset.duplicate()
	wrong["fy"] = 3.2
	check(not rules.valid_chase_destination(nav, origin, target, wrong, d, Vector2.ZERO, [], hidden), "floor height is preserved")
	wrong = nav.cell_world("out", 70, 40)
	check(not rules.valid_chase_destination(nav, origin, target, wrong, d, Vector2.ZERO, [], hidden), "solid grid cells never become destinations through snapping")
	for dest: Dictionary in [origin, offset, near, nav.cell_world("out", 100, 32), nav.cell_world("out", 71, 42)]:
		var grid_metric := rules._walk_metric(nav, target, dest)
		var cost := nav.length(nav.path(target, dest))
		check(is_equal_approx(grid_metric["distance"], cost), "low-allocation navigation metric agrees with the normal route around walls")
	var moves := 0
	for i in 30:
		var rng := RandomNumberGenerator.new()
		rng.seed = i
		var q := rules.chase_destination(nav, origin, target, Vector2.UP, [], hidden, rng.state)
		if q.is_empty(): continue
		var cell := nav.cell("out", q)
		var after := nav.length(nav.path(target, q))
		check(nav.is_free("out", cell.x, cell.y) and after >= d and after <= d + 18.0 and after >= 450.0, "landing uses connected free cell and preserves route length")
		moves += 1
	check(moves > 0, "chase teleport is reachable with real grid navigation")
	entrance.assign([NightmarePatrol.xy(target) + Vector2(-45, 0), NightmarePatrol.xy(target) + Vector2(63, 0), NightmarePatrol.xy(target) + Vector2(126, 0)])
	var next := rules.intercept(nav, target, [1.0, 0.0])
	check(not next.is_empty() and NightmarePatrol.xy(next).distance_to(entrance[1]) < 8.0, "H4 picks the nearest reachable exit ahead of the last seen heading")

	# Across a real entrance, the route contains both navigable legs and its portal cost.
	var campus_patrol := CampusData.make_patrol()
	var campus_nav := campus_patrol.nav
	var cross := campus_patrol.nightmare
	var at_door: Dictionary = campus_nav.nodes["teach1:entry"]
	var outside: Dictionary = campus_nav.nodes["out:teach"]
	var anchors := cross._approaches(campus_nav, at_door, "out")
	check(not anchors.is_empty() and is_finite(float(cross._metric(campus_nav, anchors, outside)["distance"])), "cross-region chase distance uses physical-level navigation links")
	check(cross._approaches(campus_nav, at_door, "teach4").is_empty(), "upper-floor corridors cannot become same-level landing routes")


func test_protection_and_search() -> void:
	var pm := CampusData.make_patrol()
	pm.reset()
	var point: Dictionary = pm.nav.nodes["teach1:stairs"]
	pm._put(point)
	pm.pat["safety"] = 0.0
	var ctx := {"diff": "hard", "scene":"teach1", "x":point["x"], "y":point["y"], "unobserved":func(_p: Dictionary) -> bool: return true}
	for guard: Dictionary in [{"seated":true, "at_seat":true}, {"on_leave":true}, {"nightmare_paused":true}, {"scene":"lift_teach"}, {"scene":"dream_top"}, {"scene":"dorm1", "night":true}, {"diff":"easy"}]:
		pm.set_context(ctx.merged(guard, true))
		for i in 70: pm._nightmare_step(.1)
		check(pm.pat["nightmare"]["sequence"] == 0, "no rolls while protected: " + str(guard))
	pm.set_context(ctx.merged({"chase_speed_mul":0.92}, true))
	pm.pat["nightmare"]["ability"] = "haste"
	check(is_equal_approx(pm.movement_speed(false), pm.nav.speed * 1.25) and is_equal_approx(pm.movement_speed(true), pm.chase_speed() * 1.1), "haste increases walking pace and respects the perk-adjusted pursuit cap")
	pm.set_context(ctx)
	for key: String in ["safety", "warning"]:
		pm.pat[key] = 3.6
		pm.pat["nightmare"]["ability"] = "haste"
		pm._nightmare_step(.1)
		check(pm.nightmare_ability() == "" and pm.pat["nightmare"]["sequence"] == 0, key + " suppresses enhancements")
		pm.pat[key] = 0.0
	pm.pat["nightmare"]["ability"] = "memory"
	pm.pat["lastSeen"] = point
	pm._begin_search()
	check(pm.pat["search"] == 4.5 and pm.pat["searchPlan"]["points"].size() <= 2, "memory grants 50 percent more search time and at most one extra point")
	var saved := pm.capture()
	check(pm.validate(saved).is_empty(), "enhanced search saves validate")
	pm.suspend_nightmare()
	check(pm.pat["search"] == 3.0 and pm.pat["searchPlan"]["points"].size() == 1, "a witness removes the remaining search bonus")


func _solid(parent: Node, pos: Vector3, size: Vector3, kind: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	collision.set_meta("kind", kind)
	body.add_child(collision)
	parent.add_child(body)
	body.position = pos
	return body


func test_physical_world_and_authority() -> void:
	var stage := SubViewport.new()
	stage.own_world_3d = true
	stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(stage)
	_solid(stage, Vector3(0, -0.1, 6), Vector3(12, 0.2, 12), "floor")
	var door := _solid(stage, Vector3(0, 1.3, 4), Vector3(5, 2.6, 0.12), "door")
	await _frames(2)
	var world := stage.find_world_3d()
	var eye := PatrolObservation.view(Transform3D(Basis.IDENTITY, Vector3(0, 1.65, 2)), Vector2(.7, .6), 10)
	var behind := Vector3(0, 0, 8)
	var blocked := PatrolObservation.blocked_by_structure.bind(world)
	check(PatrolObservation.hidden(behind, [eye], blocked), "live closed door occludes all three off-screen samples")
	check(PatrolObservation.can_stand(behind, world), "full body fits on the physical floor")
	check(not PatrolObservation.can_stand(Vector3(0, 0, 4), world), "closed door rejects a landing even on a navigation cell")
	check(not PatrolObservation.can_stand(Vector3(50, 0, 8), world), "unsupported floor rejects an otherwise free candidate")
	door.collision_layer = 0
	await _frames(2)
	check(not PatrolObservation.hidden(behind, [eye], blocked), "opening the physical door immediately clears the sight ray")
	stage.queue_free()
	await _frames(1)

	var room := CooperativeRoom.new()
	room.difficulty = "hard"
	room.add_member("a", "房主", true)
	room.add_member("b", "同学")
	room.ready("a", true, "none")
	room.ready("b", true, "none")
	room.begin("patrol-observation")
	room.loaded("a")
	room.loaded("b")
	var sim := CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room, 4128)
	var one := sim.actor("a")
	var two := sim.actor("b")
	two.wuda_kid().on = true
	for a: CooperativeActor in [one, two]:
		a.travel("out", {"position":[10.0, 0.0, 10.0], "yaw":0.0, "pitch":0.0})
		a.school().seated = false
		sim.physics.place(a)
	var contexts := {"a": CooperativeContext.patrol(one), "b": CooperativeContext.patrol(two)}
	two.pose["yaw"] = PI
	var authority := sim._patrol_observers(contexts)
	check(authority["run_seed"] == 4128 and authority["living_points"].size() == 2 and not authority["nightmare_paused"], "host owns the run seed and includes both living observers")
	var two_eye := sim.physics.patrol_eyes(two, Vector2(.7, .6), 10)[0] as Dictionary
	var point := PatrolNav.point("out", 90, 162)
	var feet := PatrolObservation.point_in_space(point, sim.physics.space.frame("out"))
	check(PatrolObservation.in_frame(feet + Vector3.UP, two_eye), "held perk still contributes the turned-around teammate's camera")
	check(not bool(authority["unobserved"].call(point)), "a teammate in front of the model vetoes enhancement on the host")
	two.vehicle = true
	var driver := sim.physics.patrol_eyes(two, Vector2(.7, .6), 10, {"x":0.0, "distance":12.0})
	check(driver.size() == 2 and driver[0]["pose"].basis.z.dot(driver[1]["pose"].basis.z) < -0.99, "driver and passenger rear/forward views use the detached road camera")
	two.vehicle = false
	two.choice = {"id": 1}
	check(sim._patrol_observers(contexts)["nightmare_paused"], "a protected player choice pauses the host's enhancement stream")
	two.choice = {}
	var state: Dictionary = sim.patrol.main.pat["nightmare"]
	sim.patrol.main.nightmare.draw(state, 4128)
	state["cooldown"] = 22.0
	sim.patrol.synchronize(sim.actors)
	check(two.watcher().pat["nightmare"]["rng"] == "0" and state["rng"] != "0", "only the host checkpoint contains the next RNG state")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(sim.capture()))
	sim.restore(saved)
	check(sim.patrol.main.pat["nightmare"]["rng"] == state["rng"] and sim.patrol.main.pat["nightmare"]["cooldown"] == 22.0, "co-op checkpoint restores the host decision stream and shared cooldown")
	sim.queue_free()
	await _frames(2)
