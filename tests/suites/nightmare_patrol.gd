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
