extends "res://tests/support/test_suite.gd"


func test_rules() -> void:
	_test_load_risks()
	var bag := InventoryModule.new(CampusData.rooms(), CampusData.campus())
	bag.reset()
	bag.start_hands()
	check(bag.add("coat"), "a coat fits one hand")
	var one_hand := bag.weight_speed()
	check(bag.add("brolly") and not bag.add("watch"), "each hand has one slot regardless of an item's footprint")
	var two_hands := bag.weight_speed()
	check(one_hand < 1.0 and two_hands < one_hand, "each occupied hand slows movement with no backpack")
	check(bag.slot_count() == 2 and bag.hot == ["coat", "brolly"], "hands track the two physical items")
	var full := InventoryModule.new(CampusData.rooms(), CampusData.campus())
	for _cell in full.capacity(): full.add("coin")
	var full_pack := InventoryModule.pack_entry(InventoryModule.STANDARD_PACK, "teach1", Vector3.ZERO)
	full_pack["contents"] = full._contents(full.placements())
	check(bag.put_on_pack(full_pack) and bag.slot_count() == 16 and bag.hot == ["coat", "brolly"],
		"a completely full pack can be equipped without moving either item out of hand")
	check(not bag.set_hot(0, null) and bag.hot[0] == "coat" and is_equal_approx(bag.weight_speed(), two_hands),
		"hands slow the player independently of a lightweight pack, and a blocked stow leaves the item held")
	var full_drop := bag.take_off_pack("teach1", Vector3.ZERO)
	check(full_drop.entry.contents.counts.coin == 16 and bag.hot == ["coat", "brolly"], "setting down the full pack preserves its contents and both hands")
	_test_legacy_reserve_with_hands()
	_test_previous_pack_layout()
	var starter := InventoryModule.pack_entry(InventoryModule.STANDARD_PACK, "teach1", Vector3.ZERO)
	check(bag.put_on_pack(starter) and bag.capacity() == 16 and bag.slot_count() == 0 and bag.hot == ["coat", "brolly"],
		"wearing the empty standard bag opens a separate 4x4 grid")
	check(bag.add("pill") and bag.add("pill") and bag.add("torch"), "consumables and equipment occupy separate pack cells")
	check(bag.set_hot(0, "pill", 1) and bag.set_hot(1, "torch") and bag.hot_unit(0) == 1,
		"swapping items into hands retains the exact pill copy and stores both replaced items")
	bag.sort_grid()
	check(bag.hot == ["pill", "torch"] and bag.hot_unit(0) == 1, "sorting the backpack leaves both hands untouched")
	var dropped := bag.take_off_pack("teach1", Vector3(1, 0, 2))
	bag.ground.append(dropped.entry)
	check(bag.hot == ["pill", "torch"] and bag.count("pill") == 1 and not bag.has("coat"), "the two assigned items stay in hand when the bag is set down")
	var restored := InventoryModule.new(CampusData.rooms(), CampusData.campus())
	var saved: Dictionary = JSON.parse_string(JSON.stringify(bag.capture()))
	check(restored.validate(saved).is_empty(), "the filled bag and its position validate after serializing")
	restored.restore(saved)
	check(restored.pick_up(0) == InventoryModule.STANDARD_PACK and restored.count("pill") == 2 and restored.has("coat") and restored.has("brolly"), "equipping a saved bag recovers its original contents once")
	check(restored.hot == ["pill", "torch"] and restored.hot_unit(0) == 1, "re-equipping keeps hand positions and reindexes duplicate units exactly")
	check(restored.set_hot(1, null) and restored.hot[1] == null and restored.has("torch"), "the player can return a held item to the grid")
	check(restored.ground.is_empty() and restored.pick_up(0).is_empty(), "the backpack cannot be acquired a second time")
	restored.add("leave")
	check(not restored.exposed_pack(), "a carried pass suppresses the backpack penalty")
	restored.remove("leave")
	var school := SchoolModule.new({}, {}, {}, null, restored)
	school.reset()
	school.change_san(-8.0)
	school.add_violation(10.0)
	check(is_equal_approx(school.san, 92.0) and is_equal_approx(school.viol, 13.5), "wearing preserves ordinary SAN loss and adds 35 percent violation gain")
	var event := AnomalyModule.new(CampusData.rooms(), {}, CampusData.campus())
	event.reset()
	event.set_context({"scene": "teach1", "exposed_pack": school.pack_exposed()})
	event.tick(10.0)
	check(is_equal_approx(float(event.an["next"]), 49.0), "an exposed backpack advances the anomaly clock ten percent faster")
	event.an["locked"] = true
	event.tick(10.0)
	check(is_equal_approx(float(event.an["next"]), 39.0), "a locked forecast keeps its original countdown")
	event.an["locked"] = false
	event.an["pre"] = "rain"
	event.tick(10.0)
	check(is_equal_approx(float(event.an["next"]), 29.0), "a scheduled warning keeps its original timing while wearing the bag")
	restored.add("leave")
	school.change_san(-8.0)
	school.add_violation(10.0)
	check(is_equal_approx(school.san, 84.0) and is_equal_approx(school.viol, 23.5) and not school.pack_exposed(), "the pass suppresses the backpack risk")
	var patrol := PatrolModule.new()
	var base_range := patrol.sight_range()
	patrol.set_context({"exposed_pack": true})
	check(is_equal_approx(patrol.sight_range(), base_range * 1.2), "a conspicuous backpack extends patrol sight distance")
	var old := bag.capture()
	old.erase("pack")
	old.erase("pack_uid")
	old.erase("layout")
	old.erase("equipment_charge")
	old.erase("coat_on")
	old["ground"] = []
	old["bag"] = ["pill"]
	old["counts"] = {"pill": 20}
	old["hot"] = ["pill", null]
	old["positions"] = {}
	for cell in 20: old["positions"][BagPacking.stack_key("pill", cell)] = [cell, false]
	check(bag.validate(old).is_empty(), "the old twenty-cell geometry still validates for migration")
	bag.restore(old)
	check(bag.capacity() == 16 and bag.count("pill") == 20 and bag.hot == ["pill", null] and bag.validate(bag.capture()).is_empty(),
		"migration preserves overflow units and moves the old shortcut to its hand")
	bag.reset()
	bag.start_hands()
	bag.add("coat")
	bag.add("phone")
	var large := {}
	for seed_value in 512:
		bag.set_seed(seed_value)
		bag.stocked_rooms.erase("teach2")
		bag.pending_loot.clear()
		bag.stock_room("teach2")
		var site: Variant = bag.pending_loot.find_key(InventoryModule.LARGE_PACK)
		if site == null: continue
		var cell := String(site).split(":")
		bag.start_search("teach2", int(cell[1]), int(cell[2]), Vector2.ZERO)
		bag.search_tick(2.0, "teach2", Vector2.ZERO)
		var stock := bag.pickup_entries("teach2")
		var found := stock.find_custom(func(item: Dictionary) -> bool: return item.id == InventoryModule.LARGE_PACK)
		if found >= 0:
			large = stock[found]
			break
	check(not large.is_empty(), "a rare large backpack appears in the classroom with both hands occupied")
	if large.is_empty(): return
	bag.stock_room("teach2")
	check(bag.pickup_entries("teach2").has(large), "revisiting keeps the same backpack site")
	check(bag.pick_up_loot(large) == InventoryModule.LARGE_PACK and bag.capacity() == 30 and BagPacking.columns(bag.capacity()) == 5, "the large backpack opens a 5x6 grid")
	check(bag.pick_up_loot(large).is_empty(), "the same site cannot supply another backpack")


## Check the combined effects using legal layouts. The leave slip takes a real
## slot. Ditching a bag must keep both held items and their movement cost.
func _test_load_risks() -> void:
	for kind: String in ["", InventoryModule.STANDARD_PACK, InventoryModule.LARGE_PACK]:
		for heavy: bool in [false, true]:
			for slip: bool in [false, true]:
				var bag := InventoryModule.new(CampusData.rooms(), CampusData.campus())
				bag.reset()
				bag.start_hands()
				if heavy:
					check(bag.add("coil"), "carry a heavy item")
					if not kind.is_empty() or not slip: check(bag.add("coat"), "second held item")
				if kind.is_empty() and slip: check(bag.add("leave"), "pass in a hand")
				var hands := bag.hot.duplicate()
				var hand_speed := bag.weight_speed()
				if not kind.is_empty():
					check(bag.put_on_pack(InventoryModule.pack_entry(kind, "teach1", Vector3.ZERO)), "equip " + kind)
					if heavy:
						for item: String in ["medkit", "medkit", "medkit", "atlas", "lens"]:
							check(bag.add(item), kind + " holds " + item)
						check(bag.carried_weight() >= BagPacking.FULL_PENALTY_WEIGHT, "full weight penalty is reachable")
					if slip: check(bag.add("leave"), "stow the pass in the bag")
				var exposed := not kind.is_empty() and not slip
				var full_load := not kind.is_empty() and heavy
				var school := SchoolModule.new({}, {}, CampusData.campus(), null, bag)
				school.reset()
				check(school.pack_exposed() == exposed and bag.hot == hands, "hands and exemption agree with the layout")
				check(is_equal_approx(bag.weight_speed(), hand_speed * (0.8 if full_load else 1.0))
					and is_equal_approx(bag.weight_recovery(), 0.7 if full_load else 1.0), "the pass does not erase carried mass")
				school.add_violation(10.0)
				check(is_equal_approx(school.viol, 13.5 if exposed else 10.0), "violation gain follows exposure")
				for alert: float in [0.0, 25.0, 50.0, 75.0]:
					var patrol := PatrolModule.new()
					patrol.set_context({"viol": alert})
					var sight := patrol.sight_range()
					var lock := patrol.lock_range()
					patrol.set_context({"viol": alert, "exposed_pack": school.pack_exposed()})
					var gain := 1.2 if exposed else 1.0
					check(is_equal_approx(patrol.sight_range(), sight * gain) and is_equal_approx(patrol.lock_range(), lock * gain),
						"the pack can increase patrol sight and lock exactly once at each alert level")
				for injury: float in [0.0, 25.0, 50.0, 59.0, 60.0, 99.0]:
					var body := BodyModule.new()
					body.reset()
					body.injury = injury
					for sanity: float in [1.0, 10.0, 40.0, 100.0]:
						_test_breath(school, body, sanity, bag.weight_recovery())
				if not kind.is_empty():
					check(bag.take_off_pack("teach1", Vector3.ZERO).has("entry"), "drop " + kind)
					check(bag.hot == hands and is_equal_approx(bag.weight_speed(), hand_speed) and not school.pack_exposed(),
						"dropping the pack clears its risk and weight but preserves independent hand slowdown")


func _test_breath(school: SchoolModule, body: BodyModule, sanity: float, recovery: float) -> void:
	school.san = sanity
	school.stam = 5.0
	school.tired = false
	var cap := maxf(0.0, school.stamina_max() - body.stamina_cap_drop())
	for tick in 51:
		school._stamina(0.1, true, false, false, false, recovery)
		school.apply_injury_cap(body.stamina_cap_drop())
		if tick == 0: check(school.tired, "exhaustion takes effect before recovery")
		if not school.tired: break
	check(school.stam <= cap and school.san == sanity, "recovery respects injury and leaves SAN unchanged")
	check((school.can_run() and body.can_run()) == (body.injury < 60.0), "a reachable recovery threshold never overrides severe injury")
	if body.can_run():
		check(school.stam >= minf(30.0, cap), "no early second sprint below the recovery threshold")


func _test_legacy_reserve_with_hands() -> void:
	var capacity := BagPacking.CAPACITY
	var quantity := capacity + BagPacking.LEGACY_RESERVE_ITEMS
	var positions := {}
	for unit in quantity:
		var cell := unit if unit < capacity else BagPacking.RESERVE_START + unit - capacity
		positions[BagPacking.stack_key("coin", unit)] = [cell, false]
	var pack := InventoryModule.pack_entry(InventoryModule.STANDARD_PACK, "teach1", Vector3.ZERO)
	pack["contents"] = {"bag": ["coin"], "counts": {"coin": quantity}, "positions": positions,
		"pocket": false, "separate": true}
	var bag := InventoryModule.new(CampusData.rooms(), CampusData.campus())
	bag.start_hands()
	bag.add("coin")
	bag.add("coin")
	bag.ground.append(pack)
	check(bag.validate(bag.capture()).is_empty(), "a backpack can hold its full legacy reserve while both hands hold the same item")
	check(bag.pick_up(0) == InventoryModule.STANDARD_PACK and bag.hot == ["coin", "coin"],
		"wearing the full legacy backpack keeps both held units")
	var saved := bag.capture()
	var error := bag.validate(saved)
	check(error.is_empty(), "units in both hands count separately from the backpack and reserve at save time")
	if error.is_empty():
		bag.reset()
		bag.restore(saved)
		check(bag.count("coin") == quantity + BagPacking.HANDS and bag.hot == ["coin", "coin"],
			"loading restores every reserve and hand unit after the backpack is equipped")


func _test_previous_pack_layout() -> void:
	var session := SessionFactory.create()
	session.modules.reset()
	var bag := session.modules.get_module(&"items.bag") as InventoryModule
	for kind: String in [InventoryModule.STANDARD_PACK, InventoryModule.LARGE_PACK]:
		var capacity := InventoryModule.capacity_for(kind)
		var width := BagPacking.columns(capacity)
		var legacy := session.modules.capture()
		var data: Dictionary = legacy["items.bag"]["data"]
		legacy["story.wuda_kid"]["data"]["on"] = true
		data.erase("layout")
		data["pack"] = kind
		data["bag"] = ["phone", "chalk", "coin"]
		data["positions"] = {"phone:0": [0, false], "chalk:0": [width, false], "coin:0": [capacity, true]}
		check(session.modules.validate(legacy).is_empty(), "the old phone and extra cell validate at their saved sizes")
		session.modules.restore(legacy)
		check(bag.capacity() == capacity and bag.placements()["coin:0"] == [BagPacking.POCKET_CELL, false]
			and bag.placements()["chalk:0"][0] != width and session.modules.validate(session.modules.capture()).is_empty(),
			"migration moves the old extra item into its pocket and fixes overlapping enlarged items")

		var entry := InventoryModule.pack_entry(kind, "teach1", Vector3.ZERO)
		var placements := {"torch:0": [capacity - width, false]}
		var unit := 0
		for cell in capacity:
			if cell == capacity - width: continue
			placements[BagPacking.stack_key("coin", unit)] = [cell, false]
			unit += 1
		entry["contents"] = {"bag": ["coin", "torch"], "counts": {"coin": unit},
			"positions": placements, "separate": true, "pocket": true}
		var receiver := InventoryModule.new(CampusData.rooms(), CampusData.campus())
		receiver.start_hands()
		receiver.ground.append(entry)
		check(receiver.validate(receiver.capture()).is_empty(), "a dropped old pack accepts a torch spanning its old extra cell")
		check(receiver.pick_up(0) == kind and receiver.count("coin") == unit and receiver.has("torch")
			and int(receiver.placements()["torch:0"][0]) >= BagPacking.RESERVE_START and receiver.validate(receiver.capture()).is_empty(),
			"an ordinary new wearer keeps the entire torch in reserve when it cannot fit")
		session.modules.reset()


func test_loading() -> void:
	var old_size := root.size
	root.size = Vector2i(844, 390)
	var screen := LoadingScreen.new()
	screen.theme = UISkin.THEME
	screen.reduce_motion = true
	root.add_child(screen)
	await _frames(3)
	screen.set_progress(0.47)
	screen.set_progress(0.21)
	check(screen._percent.text == "47%" and screen.find_children("*", "ProgressBar", true, false).is_empty(),
		"black oil displays progress as a stable percentage")
	screen.set_progress(1.0)
	screen.set_team(1, 2, 2)
	await _frames(3)
	check(screen._percent.text == "99%" and screen._team.visible, "the lobby displays its wait without claiming the run is ready")
	if DisplayServer.get_name() != "headless":
		check(root.get_visible_rect().encloses(screen._footer.get_global_rect()), "the progress and leave action fit the mobile landscape viewport")
		var percent := screen._percent.get_global_rect()
		check(percent.position.x < screen.size.x * 0.2 and percent.end.y > screen.size.y * 0.85
			and percent.end.x < screen._line.get_global_rect().position.x, "the percentage sits clear of the flavor text in the lower left")
	screen.finish()
	check(screen._percent.text == "100%" and not screen._team.visible, "the final percentage appears on room release")
	screen.queue_free()
	root.size = old_size
	await process_frame


func test_live() -> void:
	var app := APP.instantiate() as GameApp
	app.play_boot = false
	app.saves = SaveStore.new(_test_path.get_base_dir().path_join("school-bags.json"))
	app.settings = GameSettings.new(app.saves.side_path("school-bags-settings.json"))
	root.add_child(app)
	app.wuda_roll = func() -> float: return 1.0
	check(app.start_new_game(), "start a game at the assigned desk")
	await _frames(3)
	var bag := app.items()
	check(bag.capacity() == 2 and bag.ground.size() == 1, "a new run starts with two hands and a single seat backpack")
	if bag.ground.is_empty():
		app.queue_free()
		return
	var e: Dictionary = bag.ground[0]
	_aim(app, Vector3(e.x, e.y, e.z))
	await _frames(2)
	check(app._ground_pick_index() == 0 and app.ui.get_node("%Prompt").text.contains("背上"), "the seated player can aim at the bag on their own desk")
	app.player.request_interaction()
	check(bag.worn_pack == InventoryModule.STANDARD_PACK and app.school().seated, "interacting at the backpack equips it without standing or opening the name card")
	check(bag.add("torch") and bag.add("pill") and bag.set_hot(0, "torch"), "assign the item to keep when taking the bag off")
	var old_size := root.size
	root.size = Vector2i(844, 390)
	app.ui.set_touch_enabled(true)
	app._open_bag()
	await _frames(3)
	check(app.ui._bag_list._columns == 4 and app.ui._bag_list._rows == 4, "equipped inventory displays four rows of four")
	check(app.ui._bag_hands.visible and app.ui._bag_hands.find_child("Slot_torch", true, false) != null and not app.ui._bag_list._tiles.has("torch:0"),
		"the worn inventory shows the flashlight in a separate hand slot")
	if DisplayServer.get_name() == "headless":
		app.ui._pack_drop.pressed.emit()
		app.ui._bag_confirm.pressed.emit()
	else:
		await _tap(app.ui._pack_drop)
		check(root.get_visible_rect().encloses(app.ui._bag_confirm.get_global_rect()), "touch confirmation for removing the bag fits on screen")
		await _tap(app.ui._bag_confirm)
	check(bag.worn_pack.is_empty() and bag.has("torch") and not bag.has("pill"), "the UI puts down the physical book bag and leaves the assigned hand item")
	check(app.ui._bag_list._columns == 2 and app.ui._bag_list._rows == 1 and not app.ui._pack_drop.visible, "the two-hand UI has two cells and no pack action")
	app._close_bag()
	app.save_game(true)
	app.load_game()
	await _frames(3)
	bag = app.items()
	check(bag.worn_pack.is_empty() and bag.ground.size() == 1 and bag.ground[0].contents.bag.has("pill"), "continuing a save restores the dropped bag and inaccessible contents")
	app.body().injury = 50.0
	app.school().san = 10.0
	app.school().stam = 5.0
	for i in 180:
		app.school()._stamina(1.0 / 60.0, true, false)
		app._body_step(1.0 / 60.0)
	check(is_equal_approx(app.school().stam, 26.0) and app.school().can_run() and app.body().can_run(),
		"an injured player can recover at the effective cap after continuing a save")
	root.size = old_size
	app.queue_free()
	await _frames(3)


func _aim(app: GameApp, point: Vector3) -> void:
	var direction := app.player.scene_camera_transform().origin.direction_to(point)
	var pose := app.player.capture_pose()
	pose["yaw"] = atan2(-direction.x, -direction.z)
	pose["pitch"] = asin(direction.y)
	app.player.restore_pose(pose)


func test_cooperation() -> void:
	var room := CooperativeRoom.new()
	room.add_member("a", "房主", true)
	room.add_member("b", "队友")
	for id: String in room.members: room.ready(id, true, "none")
	room.begin("school-bags")
	for id: String in room.members: room.loaded(id)
	var sim := CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room, 619)
	await _frames(3)
	var a := sim.actor("a")
	var b := sim.actor("b")
	var first: Dictionary = sim.inventory.ground[0]
	var second: Dictionary = sim.inventory.ground[1]
	check(a.bag().capacity() == 2 and b.bag().capacity() == 2 and first["x"] != second["x"], "both members start with distinct book bags at their seats")
	check(sim.reachable(a, first) and sim.reachable(b, second), "the host sees a reachable bag from both seated anchors")
	check(sim.inventory.pickup(a, first["uid"], sim.reachable), "the host can equip its assigned book bag")
	sim.gameplay.anomaly_owner = b.id
	var shared := b.feature(&"anomaly.world") as AnomalyModule
	shared.an["next"] = 60.0
	sim.gameplay._anomaly_tick(10.0)
	check(is_equal_approx(float(shared.an["next"]), 49.0), "an exposed teammate quickens the shared clock even when another member owns it")
	check(not sim.inventory.pickup(b, first["uid"], sim.reachable), "the same UID cannot be picked up again")
	a.bag().add("phone")
	a.bag().add("pill")
	a.bag().add("pill")
	a.bag().set_hot(0, "pill")
	sim.inventory.reconcile(a)
	var phone := sim.inventory.current_uid(a.id, "phone")
	var pill := sim.inventory.current_uid(a.id, "pill", 1)
	(a.feature(&"phone.network") as PhoneModule).device["battery"] = 37.0
	var dropped := sim.gameplay.command(a, {"action": "pack_drop", "scene": a.scene_version})
	check(dropped.get("ok", false), "host drop command finds a safe floor site for the backpack: " + String(dropped.get("error", "")))
	check(a.bag().count("pill") == 1 and not a.bag().has("phone"), "only the chosen unit remains accessible to the former wearer")
	var snapshot := sim.capture()
	var error := CooperativeValidation.validate(snapshot)
	check(error.is_empty(), "co-op saves validate the packed UID ledger: " + error)
	if dropped.get("ok", false) and error.is_empty():
		var duplicate := snapshot.duplicate(true)
		duplicate["items"]["ground"].back()["units"]["pill"] = sim.inventory.current_uid(a.id, "pill")
		check(not CooperativeValidation.validate(duplicate).is_empty(), "a stored unit UID cannot also belong to a hand")
		sim.restore(snapshot)
		var packed: Dictionary = sim.inventory.ground.back()
		check(packed["units"]["phone"] == phone and packed["units"]["pill"] == pill, "readback preserves each stored item's identity")
		var reachable := func(_a: CooperativeActor, _e: Dictionary) -> bool: return true
		check(not sim.inventory.pickup(b, packed["uid"], reachable), "a teammate cannot take the owner's dropped bag")
		check(sim.inventory.pickup(a, packed["uid"], reachable), "the owner recovers the protected bag after loading")
		b.pose = a.pose.duplicate(true)
		sim.physics.place(b)
		var offer := sim.gameplay._offer_pack(a, b.id)
		check(offer.get("ok", false) and b.bag().worn_pack.is_empty(), "transfer first requires a choice from the recipient")
		room.disconnect_member(a.id)
		sim.disconnect_member(a.id)
		check(b.choice.is_empty() and b.bag().worn_pack.is_empty() and a.bag().pack_uid == packed["uid"],
			"disconnecting the owner immediately cancels a pending offer without releasing the pack")
		check(room.reconnect(a.id) and sim.gameplay._offer_pack(a, b.id).get("ok", false), "the same owner can offer the pack after reconnecting")
		sim.gameplay.choose(b, 0)
		check(sim.inventory.current_uid(b.id, "phone") == phone and sim.inventory.current_uid(b.id, "pill") == pill, "accepted transfer moves the exact item UIDs")
		check((b.feature(&"phone.network") as PhoneModule).device["battery"] == 37.0, "a phone keeps its charge across drop, load and transfer")
		sim.inventory.recover(b)
		var recovered: Dictionary = sim.inventory.ground.back()
		check(recovered["pack_owner"] == b.id and recovered["uid"] == packed["uid"] and not sim.inventory.pickup(a, recovered["uid"], reachable),
			"terminal recovery still protects the original pack and does not let a former owner reclaim it")
		check(sim.inventory.pickup(a, phone, reachable) and (a.feature(&"phone.network") as PhoneModule).device["battery"] == 37.0,
			"the phone is recoverable with its charge independently of the protected pack")
	var body := a.feature(&"body.injury") as BodyModule
	body.injury = 50.0
	a.school().san = 10.0
	a.school().stam = 25.99
	a.school().tired = true
	sim.gameplay.personal(a, 0.1)
	check(a.school().stam <= a.school().stamina_max() - body.stamina_cap_drop() and a.school().can_run(),
		"the host also releases exhaustion when the injury-adjusted bar fills")
	sim.queue_free()
	await _frames(2)
