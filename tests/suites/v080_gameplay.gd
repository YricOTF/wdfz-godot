extends "res://tests/support/test_suite.gd"


func test_branch_layouts() -> void:
	_check_cast()

	var hashes := {}
	for seed_value in 20:
		var ordinary := OtherworldLayout.new(seed_value, false)
		var boss := OtherworldLayout.new(seed_value, true)
		var path := ordinary.paths(OtherworldLayout.START)
		check(path.has(ordinary.exit_cell) and path.size() == 36 and boss.paths(OtherworldLayout.START).size() == OtherworldLayout.BOSS_SIZE.x * OtherworldLayout.BOSS_SIZE.y,
			"both maze layouts have a connected and independently sized graph")
		var step := ordinary.exit_cell
		var safe := true
		while step != OtherworldLayout.START:
			safe = safe and not ordinary.hazards.has(step)
			var point := OtherworldLayout.centre(step)
			safe = safe and ordinary.geometry.ground_at(point.x, point.z, .2) == 0.0
			step = path[step]
		check(safe, "ordinary maze has a supported route without a mandatory trap")
		hashes[hash(str(ordinary.links))] = true
	check(hashes.size() == 20, "ordinary maze seed changes the route")
	var branch := OtherworldBranch.new()
	branch.set_seed(28)
	branch.enter_maze()
	var at := OtherworldLayout.centre(OtherworldLayout.START)
	for i in 400:
		branch.step(.1, at)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(branch.capture()))
	check(branch.validate(saved).is_empty(), "running BOSS chase has a valid save")
	var restored := OtherworldBranch.new()
	restored.restore(saved)
	check(same_json(restored.capture(), saved) and restored.layout(true).links == branch.layout(true).links,
		"the maze seed, chase, ability window and replicas survive JSON")
	check(restored.replicas.size() <= OtherworldBranch.REPLICA_LIMIT, "the ability scheduler caps live replicas")


func test_branch_authority() -> void:
	var room := CooperativeRoom.new()
	for id: String in ["a", "b", "c"]:
		room.add_member(id, id, id == "a")
		room.ready(id, true, "none")
	room.begin("branch-test")
	for id: String in room.members: room.loaded(id)
	var sim := CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room, 486, false)
	var a := sim.actor("a")
	var b := sim.actor("b")
	var c := sim.actor("c")
	for member: CooperativeActor in [a, b, c]: member.entrance_exam().wake()
	sim.gameplay.finish_route(a, "face")
	check(a.fate().ended == "face" and b.branch().offered and c.branch().offered, "a personal escape offers the second route")
	sim.gameplay.personal(b, .05)
	check(b.choice.get("source") == "boss_offer", "the offer opens through the authority's choice flow")
	sim.gameplay.choose(b, 0)
	check(b.location() == OtherworldBranch.LAB and b.branch().engaged(), "accepting enters the private normal world")
	b.pose["position"] = OtherworldBranch._pack(OtherworldBranch.SERVER)
	sim.gameplay.interact(b)
	check(b.location() == OtherworldBranch.MAZE and b.branch().stage == "maze", "the story interaction places the player inside a larger maze")
	var error := CooperativeValidation.validate(sim.capture())
	check(error.is_empty(), "parallel worlds checkpoint validates: " + error)
	var chase_before := b.branch().capture()
	room.disconnect_member("b")
	sim.disconnect_member("b")
	sim.gameplay.personal(b, 1.0)
	check(same_json(chase_before, b.branch().capture()) and room.reconnect("b"), "disconnect preserves the independent chase")
	sim.gameplay.kill(c, "落下", "campus_fall", "campus_fall", false, false, true)
	check(c.fate().wake_pending and not sim.gameplay.jump_committed, "a revivable vault fall cannot close the ordinary world")
	c.fate().finish_wake()
	c.fate().diff = "hard"
	sim.gameplay.kill(c, "落下", "campus_fall", "campus_fall", false, false, true)
	check(c.fate().ended == "jump" and a.fate().ended == "face" and b.fate().ended.is_empty() and room.phase == "playing",
		"JUMP clears only unresolved ordinary participants")
	b.pose["position"] = OtherworldBranch._pack(OtherworldLayout.centre(b.branch().layout(true).exit_cell))
	b.branch().pursuer = OtherworldLayout.centre(OtherworldLayout.START)
	sim.gameplay.interact(b)
	check(b.branch().stage == "server" and b.fate().ended.is_empty(), "escaping the maze still requires the in-game server switch")
	b.pose["position"] = OtherworldBranch._pack(OtherworldBranch.SERVER)
	sim.gameplay.interact(b)
	check(b.fate().ended == "boss_true" and room.phase == "ended" and a.fate().ended == "face" and c.fate().ended == "jump",
		"successful BOSS completion closes the session without changing other results")
	sim.queue_free()
	await _frames(2)


func test_road_incidents() -> void:
	var drive := GarageModule.new(CampusData.layout("garage1"))
	drive.reset()
	drive.set_seed(50)
	drive.set_context({"diff": "hard"})
	drive.start_chase()
	drive.take_events()
	var state: Dictionary = drive.chase
	var incidents: Dictionary = state["incidents"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 174
	var pedal := {"throttle": 1.0}
	DrivingIncidents.start(incidents, state, "rear_breath", rng)
	var event_id := int(incidents["active"]["id"])
	check(drive.reply_drive(event_id) and not drive.reply_drive(event_id), "breath response is single-use")
	DrivingIncidents.start(incidents, state, "rear_breath", rng)
	for i in 17: drive.chase_step(.25, pedal)
	var events := drive.take_events().filter(func(e: Dictionary) -> bool: return e.kind == "san")
	check(events.size() == 1 and events[0].amount == -5.0 and drive.driving(), "one missed breath costs five SAN with no independent death")
	var save: Dictionary = JSON.parse_string(JSON.stringify(drive.capture()))
	check(drive.validate(save).is_empty(), "drive checkpoint carries the event clock and seed")
	drive.restore(save)
	check(drive.chase.incidents.time == incidents.time, "vehicle clock survives restore")
	state = CarChaseRules.new_state()
	state["pursuit"] = 78.0
	var failure := CarChaseRules.step(state, {}, .05)
	check(failure.get("failure", {}).get("source") == "drive_caught", "a closing chase has its own failure source")
	state = CarChaseRules.new_state()
	state["distance"] = 189.99
	state["speed"] = 20
	failure = CarChaseRules.step(state, pedal, .05)
	check(failure.get("failure", {}).get("source") == "drive_crash", "a physical impact has its own failure source")
	state = CarChaseRules.new_state()
	state.merge({"distance": 233.7, "branch": 1, "speed": 20, "nextObstacle": 2}, true)
	failure = CarChaseRules.step(state, pedal, .05)
	check(failure.get("failure", {}).get("source") == "drive_return_school", "the wrong ramp has its own failure source")
	for id: String in CarChaseRules.DEATHS:
		check(DeathCG.resolve(id, "grip") == id and not DeathCueSheet.script_for(id).is_empty(), "death scene and audio resolve independently")
	var candidates := drive.candidate_cells()
	if candidates.is_empty(): drive.car_right_cell()
	check(drive.candidate_cells().size() == 5 and drive.car_right in drive.candidate_cells(), "five indistinguishable outlines include the real car")


func test_progression_items() -> void:
	var bag := InventoryModule.new(CampusData.rooms(), CampusData.campus())
	bag.reset()
	bag.set_seed(812)
	for i in 3: bag.search_identity("shelf")
	check(not bag.has("usb") and bag.identity_search["shelf"] == 3, "the clue shelf has three searches without duplicating the USB")
	bag.stock_room("lab3")
	var pickups := bag.pickup_entries("lab3")
	var tray := pickups.find_custom(func(item: Dictionary) -> bool: return item.get("site") == "lab3:access-usb")
	check(tray >= 0 and bag.pick_up_loot(pickups[tray]) == "usb", "the network center tray contains one guaranteed physical USB")
	var packed := bag.capture()
	bag.restore(packed)
	bag.search_identity("shelf")
	check(bag.identity_search["shelf"] == 3 and bag.count("usb") == 1, "the exhausted shelf cannot roll again after loading")
	bag.search_identity("gap")
	check(bag.identity_search["gap"], "the one-time gap is independent of shelf searches")
	var counts := [0, 0]
	for seed_value in 1000:
		var pick := InventoryModule.identity_pick(seed_value, "shelf", 0)
		if pick == "id_sam": counts[0] += 1
		if pick == "id_jensen": counts[1] += 1
	check(counts[0] >= 25 and counts[0] <= 75 and counts[1] >= 70 and counts[1] <= 130, "SAM and JENSEN occupy different fixed ranges of the reward roll")
	var form := AdminForm.new()
	check(form.begin(1, "test"), "admin registration offers five questions")
	for i in AdminForm.QUESTIONS: form.select((form.option_order(i).find(0) + 1) % 4)
	check(form.validate(form.capture()).is_empty(), "a failed registration can be checkpointed before the makeup attempt")
	check(form.score == 0 and form.begin(1, "test"), "failed registration offers one makeup attempt")
	var saved := form.capture()
	check(form.validate(saved).is_empty(), "started makeup attempt serializes")
	form.restore(JSON.parse_string(JSON.stringify(saved)))
	check(form.current_index() == 0, "JSON restoration preserves the first unanswered registration question")
	for i in AdminForm.QUESTIONS:
		form.select(form.option_order(i).find(0))
		if i == 0:
			form.restore(JSON.parse_string(JSON.stringify(form.capture())))
			check(form.current_index() == 1, "a reconnected student continues with the next question")
	var graded: Dictionary = JSON.parse_string(JSON.stringify(form.capture()))
	check(form.validate(graded).is_empty(), "a passed admin checkpoint survives a network round trip")
	form.restore(graded)
	graded["score"] = AdminForm.QUESTIONS + 1
	check(not form.validate(graded).is_empty(), "impossible admin scores are rejected")
	check(form.score == AdminForm.QUESTIONS and not form.begin(1, "test"), "makeup attempt cannot be replayed")
	var kid := WudaKidModule.new()
	kid.start(true, 1.0, false)
	check(kid.withstand_capture() and kid.withstand_capture(), "the first two captures release the student")
	var restored := WudaKidModule.new()
	restored.restore(kid.capture())
	check(not restored.withstand_capture() and restored.patrol_captures == 0, "the third capture after load resets the saved count")


func test_weather_sleep_and_charging() -> void:
	var calendar := SchoolCalendar.new()
	calendar.tsec = 1400.0
	var days := SchoolModule.new()
	days.tsec = calendar.tsec
	var elapsed := calendar.sleep_overnight()
	days.advance_game_time(elapsed, SchoolClock.WAKE_TIME)
	check(calendar.day == 2 and calendar.tsec == 390.0 and days.tsec == 390.0 and days.day == 2,
		"an accepted night sleep advances the shared and personal clocks to 06:30")
	var climate := CampusWeather.new()
	climate.schedule = {"snow": 2, "fog": 3}
	var light := climate.snow_level(2, SchoolClock.DAY_START + 2)
	var heavy := climate.snow_level(2, SchoolClock.DAY_START + 38)
	var thaw := climate.snow_level(2, SchoolClock.LIGHTS_OUT + 48)
	check(heavy.x > light.x and heavy.y > light.y and light.y > 0, "snow gathers as the storm intensifies")
	check(thaw.x == 0 and thaw.y > 0 and thaw.y < 1 and climate.snow_level(3,920) == Vector2.ZERO, "snow gradually melts after lights out")
	var snow := CampusWorld.Snow.new()
	var layout := CampusData.layout("out")
	var mask := snow.mask(layout)
	check(mask.get_pixel(102*4,144*4).r == 0 and mask.get_pixel(134*4,212*4).r == 0 and mask.get_pixel(110*4,288*4).r == 0 and mask.get_pixel(121*4,112*4).r > .5, "indoor floors, bridge and pavilion are sheltered, the road is open")
	snow.build(layout)
	snow.update_snow(Vector3.ZERO,light,0)
	var flurries := snow.air.multimesh.visible_instance_count
	snow.update_snow(Vector3.ZERO,heavy,0)
	check(snow.air.multimesh.visible_instance_count > flurries and snow.air.multimesh.visible_instance_count <= 1200, "single low-tier batch follows intensity")
	snow.update_snow(Vector3.ZERO,thaw,0)
	check(snow.ground.visible and not snow.air.visible, "thaw leaves only the ground layer")
	snow.free()
	days.tsec = 800.0
	check(climate.step(days, 29.0, true, false).is_empty() and climate.speed() == .85 and climate.traction() < 1.0,
		"snow slows movement, slips and waits for a full thirty seconds")
	var state := climate.capture()
	climate.reset()
	climate.restore(state)
	check(climate.step(days, 1.0, true, false) == "snow_weather", "the thirtieth exposed second survives a save")
	check(climate.step(days, 32.0, true, true).is_empty() and climate.step(days, 32.0, false, false).is_empty(),
		"a coat and indoor shelter protect separately")
	days.day = 3
	days.tsec = 920.0
	days.san = .22
	check(climate.step(days, 1.0, true, false) == "fog_weather", "fog has its own zero-SAN death")
	var bag := InventoryModule.new(CampusData.rooms(), CampusData.campus())
	bag.add("torch", 100.0)
	bag.torch_on = true
	bag.drain_torch(1440)
	check(bag.battery("torch") == 50.0 and bag.torch_on, "flashlight capacity lasts 48 game hours")
	bag.drain_torch(1440)
	check(not bag.torch_on and bag.battery("torch") == 0.0, "zero power turns the flashlight off")
	bag.add("battery")
	check(bag.use_battery(0) and bag.battery("torch") == 10.0 and not bag.has("battery"), "one battery adds ten points exactly once")
	bag.add("power_bank")
	var phone := PhoneModule.new()
	phone.reset()
	phone.set_context({"held": true})
	for remaining: float in [100.0, 0.0]:
		phone.device["battery"] = 0.0
		bag.charge_from_bank(phone)
		check(phone.device["battery"] == 100.0 and bag.battery("power_bank") == remaining, "a 200-point bank supports two full charges")
	bag.charge["torch"] = 98.0
	bag.charge_from_phone(phone)
	check(is_equal_approx(float(phone.device["battery"]), 99.6) and bag.battery("torch") == 100.0, "only usable flashlight headroom costs phone power")
	bag.add("coin")
	var destination := InventoryModule.pack_entry(InventoryModule.LARGE_PACK, "teach1", Vector3.ZERO)
	check(bag.transfer_into_pack(destination, "torch", 0).is_empty() and destination["contents"]["equipment_charge"]["torch"] == 100.0 and not bag.has("torch"),
		"bag transfer preserves the flashlight's actual charge")


func test_exchange_phone() -> void:
	var visit := ExchangeModule.new(CampusData.patrol_nav(), CampusData.layout("out"), CampusData.campus())
	visit.reset()
	visit.s["phase"] = "waiting"
	var leader: Vector2 = visit.members()[0]
	var phone := PhoneModule.new()
	phone.reset()
	phone.set_context({"held": true})
	phone.available()
	var paper := ExchangeExamAssistance.new()
	visit.set_context({"scene": "out", "x": leader.x, "y": leader.y, "day": 2, "tsec": 700.0,
		"exchange_exam": paper, "quiz_phone": phone, "can_peek": true, "diff": "hard"})
	check(visit.use_here(), "the published qualification entry opens in the normal location")
	visit.choose(0)
	visit.take_events()
	visit.choose(3)
	check(phone.device["battery"] == 92.0 and paper.peeked_option(0) == int(visit._order("de")[0]) and paper.answers[0] == -1,
		"the language check shows one correct option through the phone without filling it")
	var save: Dictionary = JSON.parse_string(JSON.stringify(paper.capture()))
	check(paper.validate(save).is_empty(), "a partially answered language check saves its personal attention")
	var copy := ExchangeExamAssistance.new()
	copy.restore(save)
	check(copy.peeked_option(0) == paper.peeked_option(0), "the qualification hint survives a rejoin")
	visit.choose(int(visit._order("de")[0]))
	visit.choose(int(visit._order("de")[1]))
	check(paper.attention(Time.get_unix_time_from_system()) <= 15.0 and paper.attention(Time.get_unix_time_from_system()) > 13.0,
		"independent translation earns exactly one attention reduction")
	for i in range(2, ExchangeModule.QUESTIONS): visit.choose(int(visit._order("de")[i]))
	check(visit.s["passed"]["de"] == 1 and visit.s["phase"] == "waiting", "phone help preserves the existing requirement to pass both languages")


func _check_cast() -> void:
	var branch := OtherworldBranch.new()
	branch.stage = "maze"
	var maze := OtherworldMazeView.new()
	maze.boss = true
	maze.present(branch, .016)
	var scene := OtherworldEndingScene.new()
	scene.setup("jump", "lin")
	for actor: OtherworldFigure in [maze._faces[0], scene._watcher]:
		check(actor.face != null and actor.face.mesh != null and actor.animation != null,
			"the maze and its ending have a rendered, animated pursuer")
	check(scene._lamp == null and scene._indicator == null, "unused stage props are not allocated")
	scene.free()
	maze.free()
