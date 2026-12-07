extends "res://tests/support/test_suite.gd"
## Physical campus loot and player drops share the same pickup interaction.


func _bag() -> InventoryModule:
	var bag := InventoryModule.new(CampusData.rooms(), CampusData.campus())
	bag.reset()
	bag.set_seed(7)
	return bag


func test_rules() -> void:
	var bag := _bag()
	bag.add("torch")
	bag.add("chalk")
	bag.take_notices()
	check(bag.drop("torch"), "dropping still removes the item from the bag")
	bag.place_on_ground("torch", "teach1", Vector3(10.0, 0.0, 5.0))
	bag.place_on_ground("not-an-item", "teach1", Vector3.ZERO)
	check(bag.ground.size() == 1 and bag.pickup_entries("teach1").size() == 1 and bag.pickup_entries("teach2").is_empty(), "the ground keeps known items by scene only")
	var feet := Vector3(10.0, 0.0, 6.0)
	var eye := feet + Vector3(0, 1.65, 0)
	var down := Vector3(0, -1.65, -1.0)     # looking at the floor a metre ahead
	var entries := bag.pickup_entries("teach1")
	check(CooperativeGround.target(entries, feet, eye, down) == 0, "an item in reach that is looked at is the pick target")
	check(CooperativeGround.target(entries, feet, eye, Vector3(0, -1.65, 1.0)) == -1, "an item behind the view is not picked")
	check(CooperativeGround.target(entries, feet, eye, Vector3(0, 0, -1)) == -1, "looking straight ahead over an item at the feet does not pick it")
	check(CooperativeGround.target(entries, Vector3(10.0, 0.0, 8.0), Vector3(10.0, 1.65, 8.0), Vector3(0, -1.0, -1.0)) == -1, "an item out of reach is not picked")
	check(CooperativeGround.target(entries, Vector3(10.0, 3.0, 6.0), Vector3(10.0, 4.65, 6.0), Vector3(0, -4.65, -1.0)) == -1, "an item on another floor height is not picked")
	bag.place_on_ground("torch", "teach1", Vector3(10.6, 0.0, 5.0))
	entries = bag.pickup_entries("teach1")
	check(CooperativeGround.target(entries, feet, eye, Vector3(0.6, -1.65, -1.0)) == 1 and CooperativeGround.target(entries, feet, eye, down) == 0, "with two on the floor, the one looked at is taken")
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
	for id: String in ["torch", "chalk", "pen", "watch", "pill", "snack", "card", "notebook"]:
		full.add(id)
	full.take_notices()
	full.place_on_ground("coin", "teach1", Vector3.ZERO)
	check(full.pick_up(0) == "" and full.ground.size() == 1 and full.take_notices().has("我：装不下了。"), "a full bag leaves the item where it lies")
	for i in InventoryModule.GROUND_MAX + 3:
		full.place_on_ground("coin", "teach1", Vector3(i, 0, 0))
	check(full.ground.size() == InventoryModule.GROUND_MAX and is_equal_approx(float(full.ground[-1]["x"]), InventoryModule.GROUND_MAX + 2), "the ground list is bounded and keeps the newest")
	full.reset()
	check(full.ground.is_empty(), "a new run starts with nothing on the ground")
	_test_stacks()
	_test_personal_bag()
	_test_loot_rules()


func _test_loot_rules() -> void:
	var bag := _bag()
	for id: String in ["torch", "chalk", "pen", "watch", "pill", "snack", "card", "notebook"]:
		bag.add(id)
	bag.stock_room("teach1")
	var entries := bag.pickup_entries("teach1")
	var hw: Dictionary = entries[entries.find_custom(func(e: Dictionary) -> bool: return e.id == "hw")]
	check(entries.size() > 3 and bag.ground.is_empty() and not bag.has("hw"), "a full bag still discovers sparse physical loot")
	check(hw.site == "teach1:47:7" and is_equal_approx(hw.y, CampusGeometry.CLASSROOM_DESK_TOP), "homework remains on a classroom desk")
	check(bag.pick_up_loot(hw).is_empty() and bag.pickup_entries("teach1") == entries, "a failed pickup leaves all stock in place")
	bag.stock_room("teach1")
	check(bag.pickup_entries("teach1") == entries, "revisiting does not roll again")
	check(bag.remove("pen") and bag.pick_up_loot(hw) == "hw" and bag.hw_taken, "freeing one slot lets the player take the same item")
	check(bag.pick_up_loot(hw).is_empty() and bag.desk_used.has(hw.site), "a claimed site cannot be taken twice")
	var restored := _bag()
	restored.restore(JSON.parse_string(JSON.stringify(bag.capture())))
	restored.stock_room("teach1")
	check(restored.pickup_entries("teach1") == bag.pickup_entries("teach1"), "save and load preserve both stocked and collected sites")
	var repeat := _bag()
	repeat.stock_room("teach1")
	check(repeat.pickup_entries("teach1") == entries, "the same run seed and room give the same initial stock")
	repeat.stock_room("admin5")
	repeat.stock_room("lab3")
	var keys: Array = repeat.pickup_entries("admin5").filter(func(e: Dictionary) -> bool: return e.id in ["key", "roomkey"])
	check(keys.size() == 2 and keys.all(func(e: Dictionary) -> bool: return int(e.site.get_slice(":", 1)) < 9), "both route keys are available in the principal's office")
	check(repeat.pickup_entries("lab3").any(func(e: Dictionary) -> bool: return e.site == "lab3:47:13" and e.id == "usb"), "the network-center USB is guaranteed by the rack")
	var legacy := _bag().capture()
	legacy.erase("stocked_rooms")
	legacy["desk_used"] = {"teach1:47:7": true}
	legacy["pending_loot"] = {"teach1:48:7": "watch"}
	legacy["hw_taken"] = true
	check(restored.validate(legacy).is_empty(), "older slots without a stock table still validate")
	restored.restore(legacy)
	restored.stock_room("teach1")
	check(restored.pickup_entries("teach1").any(func(e: Dictionary) -> bool: return e.site == "teach1:48:7" and e.id == "watch"), "a previously discovered drawer item is placed in the scene")
	check(not restored.pickup_entries("teach1").any(func(e: Dictionary) -> bool: return e.site == "teach1:47:7" or e.id == "hw"), "legacy searched desks and the already-taken homework stay empty")
	legacy["desk_used"] = {"admin5:4:5": true, "admin5:2:2": true, "admin5:6:2": true}
	restored.restore(legacy)
	restored.stock_room("admin5")
	check(restored.pickup_entries("admin5").any(func(e: Dictionary) -> bool: return e.id == "key"), "old empty searches cannot leave a route key unavailable")


func _test_personal_bag() -> void:
	var session := SessionFactory.create()
	var bag := session.modules.get_module(&"items.bag") as InventoryModule
	var kid := session.modules.get_module(&"story.wuda_kid") as WudaKidModule
	var story := session.modules.get_module(&"story.death") as StoryModule
	session.modules.reset()
	kid.on = true
	for id: String in InventoryModule.STACKABLE: bag.add(id)
	check(bag.add("torch") and bag.slot_count() == 9 and not bag.add("phone"), "the extra slot works through the normal pickup limit")
	var saved := session.modules.capture()
	kid.on = false
	check(session.modules.validate(saved).is_empty(), "a nine-slot save validates against the saved owner's state")
	saved["story.wuda_kid"]["data"]["on"] = false
	check(not session.modules.validate(saved).is_empty(), "a nine-slot bag is invalid for an ordinary owner")
	saved.erase("story.wuda_kid")
	check(not session.modules.validate(saved).is_empty(), "an older save without the gift still uses its original capacity")
	saved["items.bag"]["data"]["bag"].erase("torch")
	check(session.modules.validate(saved).is_empty(), "an ordinary eight-slot legacy inventory remains valid")

	var table := [[0.5, "coin"]]
	check(bag._roll(table, 0.52).is_empty(), "ordinary drawers preserve the original empty tail")
	kid.on = true
	for difficulty: String in ["hard", "easy"]:
		story.diff = difficulty
		var loot_chance := 0.575 if difficulty == "hard" else 0.55625
		var boost := 1.15 if difficulty == "hard" else 1.1125
		check(bag.capacity() == 9, "the owner's extra slot stays discrete")
		check(bag._roll(table, loot_chance - 0.0001) == "coin" and bag._roll(table, loot_chance + 0.0001).is_empty(), "only the relative empty probability is reduced")
		bag.use("pill", 0.0)
		bag.use("snack", 0.0)
		check(is_equal_approx(bag.pill_t, float(CampusData.campus()["pill"]["sec"]) * boost) and is_equal_approx(bag.snack_t, float(CampusData.campus()["stamina"]["snack_sec"]) * boost), "each dose receives its owner's duration once")
		bag.add("pill")
		bag.add("snack")


func _test_stacks() -> void:
	var bag := _bag()
	for id: String in InventoryModule.STACKABLE:
		bag.add(id)
	for id: String in InventoryModule.STACKABLE:
		check(bag.add(id) and bag.count(id) == 2, "a second %s fits in its occupied slot in a full bag" % id)
	check(bag.slot_count() == 8 and not bag.add("key") and not bag.add("phone"), "new item types still need a free slot")
	bag.set_hot(0, "pill")
	bag.use_hot(0, 0)
	check(bag.count("pill") == 1 and bag.hot[0] == "pill" and bag.pill_t > 0, "using one dose retains its hotkey and applies its effect")
	bag.use_hot(0, 0)
	check(bag.count("pill") == 0 and bag.hot[0] == null, "the last dose frees the slot and hotkey")
	bag.add("torch")
	bag.pending_loot["teach1:47:7"] = "coin"
	bag.pick_up_loot({"site": "teach1:47:7", "id": "coin"})
	check(bag.count("coin") == 3 and bag.desk_used.has("teach1:47:7"), "a full bag can take a world coin into an existing stack")
	while bag.count("coin") < InventoryModule.MAX_STACK: bag.add("coin")
	bag.place_on_ground("coin", "teach1", Vector3.ZERO)
	check(bag.pick_up(0).is_empty() and bag.ground.size() == 1, "a capped stack leaves the coin on the ground")
	bag.remove("coin")
	check(bag.pick_up(0) == "coin" and bag.count("coin") == InventoryModule.MAX_STACK, "one ground instance refills exactly one space in a stack")
	var data: Dictionary = JSON.parse_string(JSON.stringify(bag.capture()))
	check(bag.validate(data).is_empty(), "stacked counts round-trip through JSON")
	var restored := _bag()
	restored.restore(data)
	check(restored.count("coin") == InventoryModule.MAX_STACK and restored.bag.size() == 8, "the restored stack occupies one slot")
	bag.remove("torch")
	check(bag.add("coin") and bag.count("coin") == 100 and bag.slot_count() == 8 and bag.bag.size() == 7, "the hundredth coin opens a second stack in a free slot")
	check(bag.drop("coin") and bag.count("coin") == 99 and bag.slot_count() == 7, "dropping the last unit in the second stack frees its slot")
	for invalid: Variant in [0, 1.5, InventoryModule.MAX_STACK + 1, "3"]:
		data.counts.coin = invalid
		check(not bag.validate(data).is_empty(), "invalid stack counts are rejected")
	data.erase("counts")
	restored.restore(data)
	check(restored.count("coin") == 1 and restored.count("snack") == 1, "saves without quantities load as individual items")
	data.counts = {"torch": 2}
	check(not bag.validate(data).is_empty(), "a forged equipment stack is rejected")
	data.erase("counts")
	data.bag = ["pill", "torch", "pill"]
	check(bag.validate(data).is_empty(), "older Web inventories can contain repeated consumable IDs")
	restored.restore(data)
	check(restored.bag == ["pill", "torch"] and restored.count("pill") == 2, "old duplicate doses are combined without losing a unit")
	var purse := _bag()
	for id: String in InventoryModule.STACKABLE: purse.add(id)
	purse.add("coin")
	purse.add("coin")
	var vendor := FacilitiesModule.new()
	vendor.set_context({"has": purse.has, "add": purse.add, "remove": purse.remove})
	vendor.set_seed(0) # The first roll dispenses a snack.
	vendor._vending()
	check(purse.count("snack") == 2 and purse.count("coin") == 2, "vending one more snack charges exactly one coin even in a full bag")
	while purse.count("snack") < InventoryModule.MAX_STACK: purse.add("snack")
	vendor.set_seed(0)
	vendor._vending()
	check(purse.count("snack") == InventoryModule.MAX_STACK and purse.count("coin") == 2, "vending refunds the coin when the prize needs an unavailable ninth slot")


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
	app._stand_up()
	app.patrol().pat["safety"] = 999.0
	app.patrol().pat["next"] = 10000.0
	app.anomaly().an["next"] = 10000.0
	app.school().tsec = 900
	var room := CampusData.layout("teach1")
	var bag := app.items()
	var homework: Dictionary = bag.pickup_entries("teach1").filter(func(e: Dictionary) -> bool: return e.id == "hw").front()
	var eye_offset := Vector3(1.0, CampusGeometry.CLASSROOM_DESK_TOP + .04 - CameraMotion.EYE, 0)
	var look_at_homework := {"position": [homework.x - 1.0, 0.05, homework.z], "yaw": -PI * .5,
		"pitch": atan2(eye_offset.y, eye_offset.x)}
	app.travel("teach1", look_at_homework, false)
	await _frames(4)
	var region := app._campus_world()
	var visible_stock := region.ground_items
	var at := region.to_global(Vector3(homework.x, homework.y, homework.z))
	var support := PhysicsRayQueryParameters3D.create(at + Vector3.UP * .05, at - Vector3.UP * .05, 3)
	var hit := region.get_world_3d().direct_space_state.intersect_ray(support)
	check(not hit.is_empty() and Vector3(hit["normal"]).y > .9, "the homework rests on the desk's physical surface")
	check(visible_stock.count() == bag.pickup_entries("teach1").size() and not bag.has("hw"), "classroom stock is already visible before interacting")
	check(app._ground_focus.get("site") == homework.site and String(app.ui.get_node("%Prompt").text).contains(bag.item_name("hw")), "the real desktop pickup ray reaches the homework and names it")
	app._campus_interact()
	await _wait_for_handoff(app)
	check(bag.has("hw") and not bag.pending_loot.has(homework.site) and bag.ground.is_empty(), "the normal interact action takes the visible homework exactly once")
	bag.remove("hw")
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
	var stock_count := bag.pickup_entries("teach1").size()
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
	var torch := world.ground_items.get_node_or_null("Ground_0_torch")
	check(world.ground_items.count() == stock_count + 1 and torch != null, "the scene shows the dropped item alongside its stock")
	var art := torch.get_node("Art") as MeshInstance3D
	check(art != null and art.mesh != null and art.mesh.get_aabb().size.y > .04 and art.mesh.get_surface_count() >= 3, "the dropped torch has a barrel, lens and switch above the floor")
	check(world.ground_items.get_children().all(func(n: Node) -> bool: return n.find_children("*", "CollisionObject3D", true, false).is_empty()), "dropped items carry no collision")
	await _tap(app.ui.bag_panel.find_child("BagClose", true, false))
	check(not app.ui.bag_open() and app.ui.touch_controls.is_visible_in_tree(), "closing the bag restores touch interactions")
	await _frames(2)
	check(app._ground_focus.is_empty(), "looking straight ahead does not target the item at the feet")
	var down_pose := app.player.capture_pose()
	down_pose["pitch"] = -1.3
	app.player.restore_pose(down_pose)
	await _frames(3)
	check(app._ground_focus.get("index") == 0 and world.ground_items.focus() == 0, "the item in front is targeted")
	check(String(app.ui.get_node("%Prompt").text).contains("拾取「手电筒」"), "the prompt offers to pick it up")
	for i in 3: bag.add("pill")
	bag.set_hot(1, "pill")
	app.save_game(true)
	app.load_game()
	app.set_physics_process(true)
	await _frames(4)
	bag = app.items()
	world = app._campus_world()
	check(bag.ground.size() == 1 and world.ground_items.count() == stock_count + 1 and not bag.pending_loot.has(homework.site), "the item on the floor and the collected stock survive save and load")
	app.ui.set_touch_enabled(true)
	await _tap(app.ui.get_node("%TouchInteract"))
	await _wait_for_handoff(app)
	check(bag.has("torch") and bag.ground.is_empty() and world.ground_items.count() == stock_count, "touch interaction picks the saved item back up once and clears that drop")
	app._open_bag()
	var pill_slot := app.ui.bag_panel.find_child("Slot_pill", true, false) as Button
	await _tap(pill_slot)
	check(pill_slot.get_node("SlotQuantity").text == "×3" and bag.hot_names()[1].ends_with("×3"), "the bag and hotbar show the saved dose count")
	await _tap(app.ui.bag_panel.find_child("Drop_pill", true, false))
	await _tap(app.ui.bag_panel.find_child("BagConfirmDrop", true, false))
	check(bag.count("pill") == 2 and bag.hot[1] == "pill" and bag.ground.size() == 1, "touch drops just one dose and preserves the hotkey")
	await _tap(app.ui.bag_panel.find_child("BagClose", true, false))
	await _frames(3)
	await _tap(app.ui.get_node("%TouchInteract"))
	check(bag.count("pill") == 3 and bag.ground.is_empty(), "touch retrieves one dose into the same stack")
	check(String(app.ui.get_node("%Prompt").text).find("拾取") < 0, "the pick prompt goes with the item")
	# Another scene does not show it; coming back does.
	app._drop_item("torch")
	var here := app.player.capture_pose()
	app.travel("teach2", _campus_pose(CampusData.layout("teach2"), stand, 0.0), false)
	await _frames(3)
	check(app._campus_world().ground_items.count() == bag.pickup_entries("teach2").size() and not app._ground_focus.has("index"), "drops lie only in the scene they were dropped in")
	app.travel("teach1", here, false)
	await _frames(3)
	check(app._campus_world().ground_items.count() == stock_count + 1 and app._ground_focus.get("index") == 0, "coming back finds the drop where it was")
	# Portal materials: still retakable at the source, and carrying one again marks it taken.
	bag.add("coil")
	app.facilities().flags["coil"] = true
	app._drop_item("coil")
	check(app.facilities().flags["coil"] == false and bag.ground.size() == 2, "a dropped door part lies on the floor and can also be taken again at the source")
	app._pick_up_world(bag.pickup_entries("teach1")[1])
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
	app._use_item("medkit")
	app._open_bag()
	app._drop_item("medkit")
	check(app.body().treat != null and app.items().count("medkit") == 1, "single-player treatment can continue with one kit left")
	app._drop_item("medkit")
	check(app.body().treat == null and app.items().ground.size() == 2, "dropping the final kit cancels treatment before the bag closes")
	app._close_bag()
	app.pause_game()
	app.resume_game()
	app._body_step(BodyModule.MEDKIT_TIME)
	check(app.body().injury == 60 and app.items().ground.size() == 2, "resuming after dropping treatment supplies cannot heal")
	app._pick_up_world(app.items().pickup_entries(app.session.world_id)[0])
	app._pick_up_world(app.items().pickup_entries(app.session.world_id)[0])
	app._use_item("medkit")
	app._body_step(1.0)
	app.save_game(true)
	app.load_game()
	await _frames(2)
	app._body_step(BodyModule.MEDKIT_TIME)
	check(app.body().treat == null and app.body().injury == 60 and app.items().count("medkit") == 2, "loading an unfinished treatment neither completes it nor consumes its supplies")
	app._open_bag()
	app._use_item("medkit")
	app._body_step(BodyModule.MEDKIT_TIME)
	check(app.body().injury == 20 and app.items().count("medkit") == 1 and app.body().treat == null, "a completed treatment spends exactly one kit and heals once")


## The redesigned bag: slot grid with capacity, a detail pane for the selected item, the same actions.
func test_bag_ui() -> void:
	var app := _app()
	await _frames(2)
	var ui := app.ui
	var entries := [
		{"id": "torch", "name": "手电筒 · 开着", "short": "手电筒", "text": "光很弱。", "hot": 0},
		{"id": "phone", "name": "手机", "short": "手机", "text": "可以查看网络工具。", "hot": -1},
		{"id": "chalk", "name": "粉笔", "short": "粉笔", "text": "白的。", "hot": 1}]
	ui.show_bag(entries, 8)
	await _frames(3)
	var grid := ui.bag_panel.find_child("BagSlots", true, false) as GridContainer
	check(ui.bag_open() and grid.get_child_count() == 8, "the bag draws one slot per capacity place")
	check((ui.bag_panel.find_child("BagCount", true, false) as Label).text == "3 / 8", "the bag shows how full it is")
	check(grid.find_child("SlotEmpty_3", false, false) != null and grid.find_child("SlotEmpty_7", false, false) != null, "the free places are drawn as empty slots")
	check(ui.bag_selected() == "torch" and (grid.get_node("Slot_torch") as Button).button_pressed, "the first item is selected when the bag opens")
	check(grid.get_node("Slot_torch").find_child("SlotHot", false, false).text == "1" and grid.get_node("Slot_chalk").find_child("SlotHot", false, false).text == "2" and grid.get_node("Slot_phone").find_child("SlotHot", false, false) == null, "hot slot badges mark the items on the hot bar")
	check((ui.bag_panel.find_child("BagDetailName", true, false) as Label).text == "手电筒 · 开着" and (ui.bag_panel.find_child("BagDetailTag", true, false) as Label).text.contains("快捷栏 1"), "the detail pane names the selected item and its hot slot")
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
	check(picked[0] == "hot1:phone", "the hot slot buttons still assign the item")
	await _tap(ui.bag_panel.find_child("Drop_phone", true, false))
	await _frames(3)
	check(picked[0] == "hot1:phone" and ui._bag_drop_row.visible and ui._bag_drop_label.text.contains("留在脚边的地上"), "丢弃 first asks, and says the item stays on the floor")
	await _tap(ui.bag_panel.find_child("BagConfirmDrop", true, false))
	check(picked[0] == "drop:phone" and not ui._bag_drop_row.visible, "confirming drops the item")
	await _tap(ui.bag_panel.find_child("Drop_phone", true, false))
	await _frames(2)
	await _tap(grid.get_node("Slot_torch"))
	check(not ui._bag_drop_row.visible, "selecting another item cancels a pending drop")
	await _tap(grid.get_node("Slot_phone"))
	ui.show_bag(entries.slice(1), 8)
	await _frames(2)
	check(ui.bag_selected() == "phone", "the selection survives a refresh while the item is still there")
	ui.show_bag([{"id":"coin", "name":"硬币", "text":"", "count":100}], 8)
	await _frames(2)
	var extra := grid.get_node("Slot_coin_1") as Button
	check(grid.get_node("Slot_coin/SlotQuantity").text == "×99" and extra.get_node("SlotQuantity").text == "×1" and ui._bag_count.text == "2 / 8",
		"the grid presents a hundred coins as one full stack and a second slot")
	await _tap(extra)
	check(extra.button_pressed and ui.bag_selected() == "coin" and ui.bag_panel.find_child("BagDetailName", true, false).text == "硬币 ×100",
		"the surplus stack is selectable and shares the total coin supply")
	ui.show_bag([], 8)
	await _frames(2)
	check(ui.bag_panel.find_child("BagEmpty", true, false) != null and (ui.bag_panel.find_child("BagCount", true, false) as Label).text == "0 / 8", "an empty bag says so")
	for size: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(800, 450), Vector2i(844, 390), Vector2i(390, 844)]:
		root.size = size
		ui.apply_text_scale(125)
		ui.show_bag(entries, 8)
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
	ui.show_hot("1 · 手电筒    2 · 空", ["torch", null], ["手电筒", "空"])
	check((ui.hud.find_child("HotName1", true, false) as Label).text == "手电筒" and (ui.hud.find_child("HotName2", true, false) as Label).text == "空", "the hot bar cards carry the item names")
	ui.show_notice("我：拿到了「手电筒」。")
	await _frames(2)
	var toast := ui.get_node("%Toast") as Label
	check(toast.visible and toast.size.x < root.get_visible_rect().size.x * 0.63 and toast.theme_type_variation == "HudPill", "notices sit on a pill sized to their text")
	app.queue_free()
	await _frames(1)
