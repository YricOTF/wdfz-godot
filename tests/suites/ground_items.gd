extends "res://tests/support/test_suite.gd"
## Dropped items lie on the floor and come back with the interact key (user change 2026-11-11).


func _bag() -> InventoryModule:
	var bag := InventoryModule.new(CampusData.rooms(), CampusData.campus())
	bag.reset()
	bag.set_seed(7)
	return bag


func _fill_single_cells(bag: InventoryModule, except: Array = []) -> void:
	for id: String in bag._items():
		if not bag.has(id) and id not in except and BagPacking.footprint(id) == Vector2i.ONE:
			bag.add(id)


func test_rules() -> void:
	var bag := _bag()
	bag.add("torch")
	bag.add("chalk")
	bag.take_notices()
	check(bag.drop("torch"), "dropping still removes the item from the bag")
	bag.place_on_ground("torch", "teach1", Vector3(10.0, 0.0, 5.0))
	bag.place_on_ground("not-an-item", "teach1", Vector3.ZERO)
	check(bag.ground.size() == 1 and bag.ground_in("teach1").size() == 1 and bag.ground_in("teach2").is_empty(), "the ground keeps known items by scene only")
	var feet := Vector3(10.0, 0.0, 6.0)
	var eye := feet + Vector3(0, 1.65, 0)
	var down := Vector3(0, -1.65, -1.0)     # looking at the floor a metre ahead
	check(bag.ground_target("teach1", feet, eye, down) == 0, "an item in reach that is looked at is the pick target")
	check(bag.ground_target("teach1", feet, eye, Vector3(0, -1.65, 1.0)) == -1, "an item behind the view is not picked")
	check(bag.ground_target("teach1", feet, eye, Vector3(0, 0, -1)) == -1, "looking straight ahead over an item at the feet does not pick it")
	check(bag.ground_target("teach1", Vector3(10.0, 0.0, 8.0), Vector3(10.0, 1.65, 8.0), Vector3(0, -1.0, -1.0)) == -1, "an item out of reach is not picked")
	check(bag.ground_target("teach1", Vector3(10.0, 3.0, 6.0), Vector3(10.0, 4.65, 6.0), Vector3(0, -4.65, -1.0)) == -1, "an item on another floor height is not picked")
	check(bag.ground_target("teach2", feet, eye, down) == -1, "an item in another scene is not picked")
	bag.place_on_ground("torch", "teach1", Vector3(10.6, 0.0, 5.0))
	check(bag.ground_target("teach1", feet, eye, Vector3(0.6, -1.65, -1.0)) == 1 and bag.ground_target("teach1", feet, eye, down) == 0, "with two on the floor, the one looked at is taken")
	bag.ground.remove_at(1)
	var saved := bag.capture()
	check(bag.validate(JSON.parse_string(JSON.stringify(saved))).is_empty(), "a save with items on the ground validates through JSON")
	var old := saved.duplicate(true)
	old.erase("ground")
	check(bag.validate(old).is_empty(), "an older save without the ground list still validates")
	var broken := saved.duplicate(true)
	broken["ground"] = [{"id": "torch", "world": "teach1", "x": "a", "y": 0, "z": 0}]
	check(not bag.validate(broken).is_empty(), "a ground entry with a bad position is rejected")
	broken["ground"] = [{"id": "nothing", "world": "teach1", "x": 0, "y": 0, "z": 0}]
	check(not bag.validate(broken).is_empty(), "a ground entry with an unknown item is rejected")
	var other := _bag()
	other.restore(JSON.parse_string(JSON.stringify(saved)))
	check(other.ground.size() == 1 and String(other.ground[0]["id"]) == "torch" and is_equal_approx(float(other.ground[0]["x"]), 10.0), "the ground list restores")
	other.restore(old)
	check(other.ground.is_empty(), "restoring an older save leaves the ground empty")
	check(bag.pick_up(0) == "torch" and bag.has("torch") and bag.ground.is_empty() and bag.take_notices().has("我：拿到了「手电筒」。"), "picking up returns the item through the ordinary bag message")
	bag.place_on_ground("chalk", "teach1", Vector3.ZERO)
	check(bag.pick_up(0) == "" and bag.ground.size() == 1 and bag.take_notices()[0].contains("已经带着一份"), "a second copy stays on the ground")
	bag.ground.clear()
	var full := _bag()
	full.add("torch")
	_fill_single_cells(full, ["coin"])
	full.take_notices()
	full.place_on_ground("coin", "teach1", Vector3.ZERO)
	check(full.pick_up(0) == "" and full.ground.size() == 1 and full.take_notices().has("我：装不下了。"), "a full bag leaves the item where it lies")
	for i in InventoryModule.GROUND_MAX + 3:
		full.place_on_ground("coin", "teach1", Vector3(i, 0, 0))
	check(full.ground.size() == InventoryModule.GROUND_MAX and is_equal_approx(float(full.ground[-1]["x"]), InventoryModule.GROUND_MAX + 2), "the ground list is bounded and keeps the newest")
	full.reset()
	check(full.ground.is_empty(), "a new run starts with nothing on the ground")
	_test_weight_and_copies()
	_test_personal_bag()
	_test_grid_rules()


func _test_personal_bag() -> void:
	var session := SessionFactory.create()
	var bag := session.modules.get_module(&"items.bag") as InventoryModule
	var kid := session.modules.get_module(&"story.wuda_kid") as WudaKidModule
	var story := session.modules.get_module(&"story.death") as StoryModule
	session.modules.reset()
	_fill_single_cells(bag, ["phone", "coin"])
	kid.on = true
	check(not bag.add("phone") and bag.add("coin") and not bag.add("coin") and bag.capacity() == BagPacking.CAPACITY
		and bag.placements()["coin:0"] == [BagPacking.POCKET_CELL, false],
		"the ordinary grid stays at sixteen cells and the independent pocket accepts one small item")
	var saved := session.modules.capture()
	kid.on = false
	check(session.modules.validate(saved).is_empty(), "the extra cell validates against the saved owner's state")
	saved["story.wuda_kid"]["data"]["on"] = false
	check(not session.modules.validate(saved).is_empty(), "the side pocket is invalid for an ordinary owner")
	saved.erase("story.wuda_kid")
	check(not session.modules.validate(saved).is_empty(), "an earlier save without the gift cannot use the side pocket")
	var old: Dictionary = saved["items.bag"]["data"]
	old.erase("positions")
	old.erase("separate")
	old.erase("pack")
	old.erase("pack_uid")
	old.erase("layout")
	old["bag"] = ["brolly", "coat", "phone", "pen", "watch", "pill", "snack", "card"]
	check(session.modules.validate(saved).is_empty(), "an ordinary eight-stack legacy inventory remains valid")
	for id: String in bag.bag.duplicate(): bag.remove(id)
	bag.add("pill")
	bag.add("snack")

	var table := [[0.5, "coin"]]
	check(bag._roll(table, 0.52).is_empty(), "ordinary drawers preserve the original empty tail")
	kid.on = true
	for difficulty: String in ["hard", "easy"]:
		story.diff = difficulty
		var duration := 0.64 if difficulty == "hard" else 0.68
		var loot_chance := 0.575 if difficulty == "hard" else 0.55625
		var boost := 1.15 if difficulty == "hard" else 1.1125
		check(bag.capacity() == BagPacking.CAPACITY and bag.extra_pocket() and is_equal_approx(bag.search_seconds(), duration),
			"search uses the owner's difficulty while the pocket stays independent")
		bag.start_search("teach1", 0, 0, Vector2.ZERO)
		bag.search_tick(duration * 0.5, "teach1", Vector2.ZERO)
		check(is_equal_approx(bag.search_progress(), 0.5), "the ring uses the same duration as search completion")
		bag.cancel_search()
		check(bag._roll(table, loot_chance - 0.0001) == "coin" and bag._roll(table, loot_chance + 0.0001).is_empty(), "only the relative empty probability is reduced")
		bag.use("pill", 0.0)
		bag.use("snack", 0.0)
		check(is_equal_approx(bag.pill_t, float(CampusData.campus()["pill"]["sec"]) * boost) and is_equal_approx(bag.snack_t, float(CampusData.campus()["stamina"]["snack_sec"]) * boost), "each dose receives its owner's duration once")
		bag.add("pill")
		bag.add("snack")


func _test_weight_and_copies() -> void:
	var bag := _bag()
	check(CampusData.campus()["items"].keys().all(func(id: String) -> bool: return BagPacking.WEIGHTS.has(id) and BagPacking.weight(id) > 0),
		"each campus item has an explicit positive weight")
	bag.start_hands()
	bag.put_on_pack(InventoryModule.pack_entry(InventoryModule.LARGE_PACK, "teach1", Vector3.ZERO))
	for id: String in InventoryModule.REPEATABLE:
		check(bag.add(id) and bag.add(id), "two copies of %s can be carried in separate cells" % id)
	check(bag.placements().size() == 16, "each copy has its own position")
	check(bag.carried_weight() == BagPacking.weight(InventoryModule.LARGE_PACK) + 2 * InventoryModule.REPEATABLE.reduce(func(total: int, id: String) -> int: return total + BagPacking.weight(id), 0),
		"all copies and the empty pack contribute to weight")
	check(bag.weight_speed() == 1.0 and bag.weight_recovery() == 1.0, "light loads have no penalty")
	bag.set_hot(0, "pill")
	var first: Array = bag.placements()["pill:0"].duplicate()
	bag.use("pill", 0.0, 1)
	check(bag.count("pill") == 1 and bag.hot[0] == "pill" and bag.placements()["pill:0"] == first,
		"using the second pill frees its exact position")
	bag.use_hot(0, 0.0)
	check(bag.count("pill") == 0 and bag.hot[0] == null, "using the last pill clears its shortcut")

	bag.reset()
	bag.start_hands()
	bag.put_on_pack(InventoryModule.pack_entry(InventoryModule.LARGE_PACK, "teach1", Vector3.ZERO))
	for id: String in ["coat", "medkit", "brolly", "coil", "atlas"]:
		check(bag.add(id), "%s fits" % id)
	check(bag.weight_speed() < 1.0 and bag.weight_recovery() < bag.weight_speed(), "a heavy load reduces movement and recovery")
	check(bag.add("torch") and bag.add("medkit") and bag.carried_weight() > BagPacking.FULL_PENALTY_WEIGHT and bag.add("coin"),
		"weight does not restrict pickups when the grid has room")
	var packed_speed := bag.weight_speed()
	var total_weight := bag.carried_weight()
	check(bag.set_hot(0, "torch") and bag.carried_weight() == total_weight and bag.weight_speed() < packed_speed,
		"holding an item adds its own slowdown while total carried weight stays the same")
	bag.reset()
	for i in bag.capacity(): check(bag.add("coin"), "each coin fills a cell")
	bag.place_on_ground("coin", "teach1", Vector3.ZERO)
	check(bag.pick_up(0).is_empty(), "a full grid refuses another coin even at low weight")
	check(bag.drop("coin", 5) and bag.pick_up(0) == "coin", "freeing one position allows one pickup")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(bag.capture()))
	check(bag.validate(saved).is_empty(), "separate units round-trip through JSON")
	var restored := _bag()
	restored.restore(saved)
	check(restored.slot_count() == bag.capacity(), "every coin still has a cell after loading")

	saved.erase("separate")
	saved.erase("pack")
	saved.erase("pack_uid")
	saved.erase("layout")
	saved["counts"] = {"coin": 100}
	saved["positions"] = {"coin:0": [4, false], "coin:1": [8, false]}
	check(bag.validate(saved).is_empty(), "legacy grid stacks are valid before migration")
	restored.restore(saved)
	check(restored.slot_count() == 100 and restored.placements()["coin:99"][0] == 7
		and restored.validate(restored.capture()).is_empty(),
		"migration keeps every unit and converts the old corner that fits the narrower grid")
	saved["counts"] = {"torch": 2}
	check(not bag.validate(saved).is_empty(), "a forged equipment count is rejected")

	var day := SchoolModule.new()
	day.stam = 30.0
	day._stamina(1.0, false, false, false, false, 0.7)
	check(is_equal_approx(day.stam, 38.4), "heavy load scales the actual stamina recovery rate")


func _test_grid_rules() -> void:
	var bag := _bag()
	bag.add("brolly")
	bag.add("watch")
	bag.add("coat")
	check(bag.slot_count() == 9, "a long umbrella, watch and folded coat occupy 4, 1 and 4 cells")
	var umbrella := BagPacking.stack_key("brolly", 0)
	var watch := BagPacking.stack_key("watch", 0)
	check(bag.move_stack(watch, 15, false) and not bag.move_stack(umbrella, 14, true), "rotation cannot wrap through the backpack edge")
	check(bag.move_stack(watch, 11, false) and bag.move_stack(umbrella, 12, true) and not bag.move_stack(watch, 13, false),
		"a rotated tile prevents other items from occupying its covered cells")
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(bag.capture()))
	check(bag.validate(snapshot).is_empty(), "rotated layout validates after JSON serialization")
	var restored := _bag()
	restored.restore(snapshot)
	check(int(restored.placements()[umbrella][0]) == 12 and restored.placements()[umbrella][1], "restoring keeps the precise tile location and rotation")
	snapshot.positions[watch] = [13, false]
	check(not bag.validate(snapshot).is_empty(), "overlapping saved positions are rejected")
	var sparse := _bag()
	var singles: Array[String] = []
	var cells := [0, 2, 5, 7, 8, 10, 13, 15]
	for id: String in sparse._items():
		if BagPacking.footprint(id) == Vector2i.ONE and singles.size() < cells.size(): singles.append(id)
	for id: String in singles: sparse.add(id)
	for index in range(singles.size() - 1, -1, -1):
		sparse.move_stack(BagPacking.stack_key(singles[index], 0), cells[index], false)
	check(sparse.slot_count() == 8 and not sparse.can_add("torch"), "a checkerboard of empty cells cannot fit a two-cell flashlight")
	sparse.sort_grid()
	check(sparse.can_add("torch"), "sorting frees contiguous space")

	var legacy := bag.capture()
	legacy.erase("positions")
	legacy.erase("separate")
	legacy.erase("pack")
	legacy.erase("pack_uid")
	legacy.erase("layout")
	legacy.bag = ["coat", "coat", "coat", "coat", "coat", "coat", "coat", "coat"]
	legacy.hot = ["coat", null]
	check(bag.validate(legacy).is_empty(), "full old saves remain valid")
	restored.restore(legacy)
	check(restored.bag == legacy.bag and restored.hot[0] == "coat" and restored.validate(restored.capture()).is_empty(),
		"legacy overflow preserves every item and hotkey in a loadable grid")


func _app() -> GameApp:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir() + "/ground/slot.json")
	app.settings = GameSettings.new(_test_path.get_base_dir() + "/ground/settings.json")
	root.add_child(app)
	return app


func _wait_for_handoff(app: GameApp) -> void:
	for _frame in 90:
		if app._ground_handoff.is_empty(): break
		await _frames(1)
	check(app._ground_handoff.is_empty(), "the item passes between hand and floor within the gesture")


func test_app() -> void:
	var old_size := root.size
	var old_scale := root.content_scale_size
	var app := _app()
	await _frames(2)
	app.wuda_roll = func() -> float: return 1.0
	app.start_new_game("easy", "none")
	await _frames(2)
	app._pick_up_ground(0)
	app._stand_up()
	app.patrol().pat["safety"] = 999.0
	app.patrol().pat["next"] = 10000.0
	app.anomaly().an["next"] = 10000.0
	app.school().tsec = 900
	var room := CampusData.layout("teach1")
	var stand := Vector2.ZERO
	for r in range(2, (room["grid"] as Array).size() - 2):
		var row := String(room["grid"][r])
		for c in range(2, row.length() - 2):
			if row.substr(c, 1) == "." and row.substr(c, 3) == "..." and String(room["grid"][r - 1]).substr(c, 3) == "..." and String(room["grid"][r + 1]).substr(c, 3) == "...":
				stand = CampusGeometry.tile_center(room, c + 1, r)
				break
		if stand != Vector2.ZERO:
			break
	app.travel("teach1", _campus_pose(room, stand, 0.0), false)
	await _frames(4)
	var bag := app.items()
	bag.add("torch")
	bag.take_notices()
	bag.set_hot(0, "torch")
	root.size = Vector2i(390, 844)
	app.ui.set_touch_enabled(true)
	await _frames(3)
	await _tap(app.ui._touch_buttons["manual"])
	for button: Button in app.ui.notes_panel.entries.find_children("*", "Button", true, false):
		if button.text == "背包":
			app.ui.notes_panel._body.ensure_control_visible(button)
			await _tap(button)
			break
	await _tap(app.ui.bag_panel.find_child("Slot_torch", true, false))
	var drop := app.ui.bag_panel.find_child("Drop_torch", true, false) as Button
	check(app.ui.bag_open() and not app.ui.touch_controls.is_visible_in_tree() and app.ui._bag_scroll.get_global_rect().encloses(drop.get_global_rect()), "the portrait bag exposes the selected item's drop button to touch")
	await _tap(drop)
	await _tap(app.ui.bag_panel.find_child("BagKeep", true, false))
	check(bag.has("torch") and bag.hot[0] == "torch" and bag.ground.is_empty(), "keeping the item by touch preserves the hot slot and bag")
	await _tap(drop)
	var confirm := app.ui.bag_panel.find_child("BagConfirmDrop", true, false) as Button
	check(confirm.is_visible_in_tree() and root.get_visible_rect().encloses(confirm.get_global_rect()), "portrait confirmation fits on the screen")
	await _tap(confirm)
	check(bag.hot[0] == null, "confirming a touch drop releases the hot slot")
	await _wait_for_handoff(app)
	var world := app._campus_world()
	check(not bag.has("torch") and bag.ground.size() == 1 and String(bag.ground[0]["world"]) == "teach1", "dropping in a classroom leaves the item on the floor")
	check(world.ground_items.count() == 1 and world.ground_items.find_child("Ground_0_torch", true, false) != null, "the scene shows the dropped item")
	var art := world.ground_items.find_child("Art", true, false) as MeshInstance3D
	check(art != null and art.mesh != null and art.mesh.get_aabb().size.y > .04 and art.mesh.get_surface_count() >= 3, "the dropped torch has a barrel, lens and switch above the floor")
	check(world.ground_items.get_children().all(func(n: Node) -> bool: return n.find_children("*", "CollisionObject3D", true, false).is_empty()), "dropped items carry no collision")
	await _tap(app.ui.bag_panel.find_child("BagClose", true, false))
	check(not app.ui.bag_open() and app.ui.touch_controls.is_visible_in_tree(), "closing the bag restores touch interactions")
	await _frames(2)
	check(app._ground_target == -1, "looking straight ahead does not target the item at the feet")
	var down_pose := app.player.capture_pose()
	down_pose["pitch"] = -1.3
	app.player.restore_pose(down_pose)
	await _frames(3)
	check(app._ground_target == 0 and world.ground_items.focus() == 0, "the item in front is targeted")
	check(String(app.ui.get_node("%Prompt").text).contains("拾取「手电筒」"), "the prompt offers to pick it up")
	for i in 3: bag.add("pill")
	bag.set_hot(1, "pill")
	app.save_game(true)
	app.load_game()
	app.set_physics_process(true)
	await _frames(4)
	bag = app.items()
	world = app._campus_world()
	check(bag.ground.size() == 1 and world.ground_items.count() == 1, "the item on the floor survives save and load")
	app.ui.set_touch_enabled(true)
	await _tap(app.ui.get_node("%TouchInteract"))
	await _wait_for_handoff(app)
	check(bag.has("torch") and bag.ground.is_empty() and world.ground_items.count() == 0, "touch interaction picks the saved item back up once and clears the floor")
	app._open_bag()
	var pill_slot := app.ui.bag_panel.find_child("Slot_pill_1", true, false) as Button
	await _tap(pill_slot)
	check(pill_slot.get_node_or_null("SlotQuantity") == null and app.ui.bag_panel.find_child("Slot_pill_2", true, false) != null, "the loaded doses have separate tiles")
	await _tap(app.ui.bag_panel.find_child("Drop_pill", true, false))
	await _tap(app.ui.bag_panel.find_child("BagConfirmDrop", true, false))
	check(bag.count("pill") == 2 and bag.hot[1] == "pill" and bag.ground.size() == 1, "touch drops a stored dose and preserves the separately held dose")
	await _tap(app.ui.bag_panel.find_child("BagClose", true, false))
	await _frames(3)
	await _tap(app.ui.get_node("%TouchInteract"))
	check(bag.count("pill") == 3 and bag.ground.is_empty(), "touch retrieves one dose into a separate cell")
	check(String(app.ui.get_node("%Prompt").text).find("拾取") < 0, "the pick prompt goes with the item")
	# Another scene does not show it; coming back does.
	app._drop_item("torch")
	var here := app.player.capture_pose()
	app.travel("teach2", _campus_pose(CampusData.layout("teach2"), stand, 0.0), false)
	await _frames(3)
	check(app._campus_world().ground_items.count() == 0 and app._ground_target == -1, "items lie only in the scene they were dropped in")
	app.travel("teach1", here, false)
	await _frames(3)
	check(app._campus_world().ground_items.count() == 1 and app._ground_target == 0, "coming back finds the item where it was")
	# Portal materials: still retakable at the source, and carrying one again marks it taken.
	bag.add("coil")
	app.facilities().flags["coil"] = true
	app._drop_item("coil")
	check(app.facilities().flags["coil"] == false and bag.ground.size() == 2, "a dropped door part lies on the floor and can also be taken again at the source")
	app._pick_up_ground(1)
	check(bag.has("coil") and app.facilities().flags["coil"] == true, "picking the door part up marks it carried again")
	bag.add("pen")
	bag.set_hot(1, "pen")
	var before := bag.ground.duplicate(true)
	var above := app.player.capture_pose()
	above.position[1] += 40.0
	app.player.restore_pose(above)
	app._drop_item("pen")
	check(bag.has("pen") and bag.hot[1] == "pen" and bag.ground == before, "without floor support a failed drop preserves inventory and existing ground items")
	app.player.restore_pose(here)
	while bag.ground.size() < InventoryModule.GROUND_MAX:
		bag.place_on_ground("chalk", "teach2", Vector3.ZERO)
	before = bag.ground.duplicate(true)
	app._drop_item("pen")
	check(bag.has("pen") and bag.hot[1] == "pen" and bag.ground == before, "a full ground list cannot evict another item on a manual drop")
	bag.ground.clear()
	await _test_treatment_ownership(app)
	root.size = old_size
	root.content_scale_size = old_scale
	app.return_to_menu()
	await _frames(2)
	app.queue_free()
	await _frames(1)


func _test_treatment_ownership(app: GameApp) -> void:
	app.body().injury = 60
	app.items().add("medkit")
	app.items().add("medkit")
	app._open_bag()
	app.ui.select_bag_item("medkit", 1)
	app._use_item("medkit")
	app._open_bag()
	app.ui.select_bag_item("medkit", 0)
	app._drop_item("medkit")
	check(app.body().treat != null and app.body().treat["unit"] == 0 and app.items().count("medkit") == 1,
		"removing an earlier kit preserves the selected treatment kit and updates its index")
	app._drop_item("medkit")
	check(app.body().treat == null and app.items().ground.size() == 2, "dropping the final kit cancels treatment before the bag closes")
	app._close_bag()
	app.pause_game()
	app.resume_game()
	app._body_step(BodyModule.MEDKIT_TIME)
	check(app.body().injury == 60 and app.items().ground.size() == 2, "resuming after dropping treatment supplies cannot heal")
	app._pick_up_ground(0)
	app._pick_up_ground(0)
	app._use_item("medkit")
	app._body_step(1.0)
	app.save_game(true)
	app.load_game()
	await _frames(2)
	app._body_step(BodyModule.MEDKIT_TIME)
	check(app.body().treat == null and app.body().injury == 60 and app.items().count("medkit") == 2, "loading an unfinished treatment neither completes it nor consumes its supplies")
	app._open_bag()
	var first_position: Array = app.items().placements()["medkit:0"].duplicate()
	app.ui.select_bag_item("medkit", 1)
	app._use_item("medkit")
	app._body_step(BodyModule.MEDKIT_TIME)
	check(app.body().injury == 20 and app.items().count("medkit") == 1 and app.body().treat == null
		and app.items().placements()["medkit:0"] == first_position, "a completed treatment spends the selected kit and heals once")


func _drag_bag(from: Vector2, to: Vector2, touch: bool) -> void:
	var begin := root.get_final_transform() * from
	var end := root.get_final_transform() * to
	if touch:
		var press := InputEventScreenTouch.new()
		press.index = 1
		press.pressed = true
		press.position = begin
		Input.parse_input_event(press)
		await _frames(1)
		var motion := InputEventScreenDrag.new()
		motion.index = 1
		motion.position = end
		motion.relative = end - begin
		Input.parse_input_event(motion)
		await _frames(1)
		var release := InputEventScreenTouch.new()
		release.index = 1
		release.position = end
		Input.parse_input_event(release)
	else:
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = begin
		Input.parse_input_event(press)
		await _frames(1)
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion.position = end
		motion.relative = end - begin
		Input.parse_input_event(motion)
		await _frames(1)
		var release := InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_LEFT
		release.position = end
		Input.parse_input_event(release)
	await _frames(12)


## The redesigned bag: slot grid with capacity, a detail pane for the selected item, the same actions.
func test_bag_ui() -> void:
	var app := _app()
	await _frames(2)
	var ui := app.ui
	var entries := [
		{"id": "torch", "name": "手电筒 · 开着", "short": "手电筒", "text": "光很弱。"},
		{"id": "phone", "name": "手机", "short": "手机", "text": "可以查看网络工具。"},
		{"id": "chalk", "name": "粉笔", "short": "粉笔", "text": "白的。"}]
	ui.show_bag(entries, BagPacking.CAPACITY, {"torch:0": [0, false], "phone:0": [1, false], "chalk:0": [2, false]})
	await _frames(3)
	var grid := ui.bag_panel.find_child("BagSlots", true, false) as BackpackGrid
	check(ui.bag_open() and grid.get_child_count() == 3, "three items draw three independent tiles")
	check((ui.bag_panel.find_child("BagCount", true, false) as Label).text == "5 / 16", "the bag reports the exact covered cells")
	var torch_tile := grid.get_node("Slot_torch") as Button
	var phone_tile := grid.get_node("Slot_phone") as Button
	var chalk_tile := grid.get_node("Slot_chalk") as Button
	check(torch_tile.size.y > chalk_tile.size.y * 1.9 and torch_tile.size.is_equal_approx(phone_tile.size),
		"both the flashlight and phone visibly span two rows")
	check(ui.bag_selected() == "torch" and (grid.get_node("Slot_torch") as Button).button_pressed, "the first item is selected when the bag opens")
	check(grid.find_child("SlotHot", true, false) == null, "stored equipment has no hand badge")
	check((ui.bag_panel.find_child("BagDetailName", true, false) as Label).text == "手电筒 · 开着" and (ui.bag_panel.find_child("BagDetailTag", true, false) as Label).text.contains("420 g"), "the detail pane names the selected item and reports its weight")
	var moves: Array = []
	ui.item_move_requested.connect(func(key: String, cell: int, rotated: bool) -> void: moves.append([key, cell, rotated]))
	var start := torch_tile.get_global_rect().position + Vector2(14, 14)
	var destination := start + Vector2(grid._step * 3, grid._step * 2)
	await _drag_bag(start, destination, true)
	check(moves == [["torch:0", 11, false]], "a real finger drag snaps a tall tile to its upper-left destination")
	await _drag_bag(start, start + Vector2(grid._step, 0), false)
	check(moves.size() == 1, "a mouse drop over an occupied cell returns the tile and makes no move")
	await _drag_bag(start, destination, false)
	check(moves.size() == 2 and moves.back() == ["torch:0", 11, false], "the same destination works with the mouse")
	ui.select_bag_item("phone")
	await _frames(2)
	var rotated_positions := {"torch:0": [8, false], "phone:0": [1, false], "chalk:0": [2, false]}
	ui.show_bag(entries, BagPacking.CAPACITY, rotated_positions)
	await _frames(10)
	ui.select_bag_item("torch")
	await _tap(ui.bag_panel.find_child("BagRotate", true, false))
	check(moves.size() == 3 and moves.back() == ["torch:0", 8, true], "the on-screen rotate action requests the exact new footprint")
	ui.show_bag(entries, BagPacking.CAPACITY)
	await _frames(10)
	var picked := [""]
	ui.item_drop_requested.connect(func(id: String) -> void: picked[0] = "drop:" + id)
	ui.item_use_requested.connect(func(id: String) -> void: picked[0] = "use:" + id)
	ui.item_hot_requested.connect(func(i: int, id: String) -> void: picked[0] = "hot%d:%s" % [i, id])
	await _tap(grid.get_node("Slot_phone"))
	check(ui.bag_selected() == "phone" and not (grid.get_node("Slot_torch") as Button).button_pressed, "tapping another slot moves the selection")
	check(ui.bag_panel.find_child("Item_torch_-1", true, false) == null and ui.bag_panel.find_child("Item_phone_-1", true, false) != null, "the actions belong to the selected item only")
	await _tap(ui.bag_panel.find_child("Item_phone_-1", true, false))
	check(picked[0] == "use:phone", "使用 uses the selected item")
	await _tap(ui.bag_panel.find_child("Item_phone_1", true, false))
	check(picked[0] == "hot1:phone", "the right hand button assigns the item")
	await _tap(ui.bag_panel.find_child("Drop_phone", true, false))
	await _frames(3)
	check(picked[0] == "hot1:phone" and ui._bag_drop_row.visible and ui._bag_drop_label.text.contains("留在脚边的地上"), "丢弃 first asks, and says the item stays on the floor")
	await _tap(ui.bag_panel.find_child("BagConfirmDrop", true, false))
	check(picked[0] == "drop:phone" and not ui._bag_drop_row.visible, "confirming drops the item")
	await _tap(ui.bag_panel.find_child("Drop_phone", true, false))
	await _frames(2)
	await _tap(grid.get_node("Slot_torch"))
	check(not ui._bag_drop_row.visible, "selecting another item cancels a pending drop")
	var held := {"torch:0": [BagPacking.hand_cell(0, BagPacking.CAPACITY), false], "phone:0": [1, false],
		"chalk:0": [BagPacking.hand_cell(1, BagPacking.CAPACITY), false]}
	ui.show_bag(entries, BagPacking.CAPACITY, held)
	await _frames(3)
	var left := ui._bag_hands.find_child("Slot_torch", true, false) as Button
	var right := ui._bag_hands.find_child("Slot_chalk", true, false) as Button
	check(left != null and right != null and grid.get_child_count() == 1, "held items get independent tiles outside the grid")
	if left != null and right != null:
		check(left.get_node("SlotHot").text == "1" and right.get_node("SlotHot").text == "2", "hand badges show the actual left and right slot")
		await _tap(left)
		await _tap(ui.bag_panel.find_child("BagStowHand", true, false))
		check(picked[0] == "hot0:", "a held item can be stowed from its details")
	await _tap(grid.get_node("Slot_phone"))
	ui.show_bag(entries.slice(1), BagPacking.CAPACITY)
	await _frames(2)
	check(ui.bag_selected() == "phone", "the selection survives a refresh while the item is still there")
	ui.show_bag([entries[0], entries[2]], BagPacking.CAPACITY,
		{"torch:0": [3, false], "chalk:0": [BagPacking.POCKET_CELL, false]}, InventoryModule.STANDARD_PACK, true)
	await _frames(2)
	var pocket := ui._bag_hands.find_child("BagPocket", true, false)
	check(grid._rows == 4 and grid._columns == 4 and ui._bag_count.text == "2 / 16"
		and pocket != null and pocket.has_node("Slot_chalk"), "the filled pocket does not create a fifth row or change the grid count")
	var coins := {"id":"coin", "name":"硬币", "text":"", "count":2, "uid":"item-1", "unit_uids":["item-1", "item-2"]}
	ui.show_bag([coins], 20)
	await _frames(2)
	var extra := grid.get_node("Slot_coin_1") as Button
	check(grid.get_node("Slot_coin").get_node_or_null("SlotQuantity") == null and extra.get_node_or_null("SlotQuantity") == null and ui._bag_count.text == "2 / 20",
		"each coin has its own slot with no stack badge")
	await _tap(extra)
	check(extra.button_pressed and ui.bag_selected() == "coin" and ui.bag_panel.find_child("BagDetailName", true, false).text == "硬币",
		"the second coin is independently selectable")
	await _tap(ui.bag_panel.find_child("Drop_coin", true, false))
	check(ui._bag_drop_row.visible, "the second coin can be marked for dropping")
	coins["unit_uids"] = ["item-1", "item-3"]
	ui.show_bag([coins], 20)
	check(not ui._bag_drop_row.visible, "replacing the selected copy cancels its drop confirmation")
	ui.show_bag([], 20)
	await _frames(2)
	check(ui.bag_panel.find_child("BagEmpty", true, false) != null and (ui.bag_panel.find_child("BagCount", true, false) as Label).text == "0 / 20", "an empty bag says so")
	for size: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(800, 450), Vector2i(844, 390), Vector2i(390, 844)]:
		root.size = size
		ui.apply_text_scale(125)
		ui.show_bag(entries, 20)
		await _frames(4)
		var visible := root.get_visible_rect()
		var close := ui.bag_panel.find_child("BagClose", true, false) as Control
		check(visible.encloses(ui.bag_panel.get_global_rect()) and visible.encloses(close.get_global_rect()), "the bag and its close button fit a %dx%d window" % [size.x, size.y])
		var discard := ui.bag_panel.find_child("Drop_" + ui.bag_selected(), true, false) as Button
		ui._bag_scroll.ensure_control_visible(discard)
		await _frames(2)
		check(visible.encloses(discard.get_global_rect()) and ui._bag_scroll.get_global_rect().encloses(discard.get_global_rect()), "drop fits at large text size on " + str(size))
	ui.apply_text_scale(100)
	root.size = Vector2i(960, 540)
	ui.hide_bag()
	ui.set_mode("play")
	ui.show_hot("1 · 手电筒    2 · 空", ["torch", null], ["手电筒", "空"])
	check(ui._hot_art[0].visible and ui._hot_art[0].texture == UIArt.item("torch") and not ui._hot_art[1].visible,
		"the held shortcut shows its portrait, while the empty one shows only its number")
	ui.show_notice("我：拿到了「手电筒」。")
	await _frames(2)
	var toast := ui.get_node("%Toast") as Label
	check(not toast.visible and ui._player_caption.is_visible_in_tree() and ui._player_caption.text == "我：拿到了「手电筒」。",
		"first-person notices use the dedicated frameless caption")
	app.queue_free()
	await _frames(1)
