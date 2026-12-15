extends SceneTree
## Controlled rule fixtures. These exercise real feature adapters, not natural playthroughs.
var checks := 0
var failures := 0
var sim: CooperativeSimulation


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL: ", message)


func fresh() -> void:
	if is_instance_valid(sim):
		sim.queue_free()
		await process_frame
	var room := CooperativeRoom.new()
	room.add_member("a", "房主", true)
	room.add_member("b", "队友")
	room.ready("a", true, "none")
	room.ready("b", true, "none")
	room.begin("authority-fixture")
	room.loaded("a")
	room.loaded("b")
	sim = CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room, 421)
	await physics_frame
	await physics_frame
	for id: String in ["a", "b"]:
		check(sim.inventory.pickup(sim.actor(id), sim.inventory.ground.front()["uid"], sim.reachable),
			"equip the seat backpack for the inventory scenarios")


func command(a: CooperativeActor, action: String, fields: Dictionary = {}) -> Dictionary:
	if action in ["cancel", "terminal", "mic"] and not fields.has("operation_id"): fields["operation_id"] = sim.gameplay.operation_id(a)
	if action in ["choice", "cancel"] and not fields.has("choice_id"): fields["choice_id"] = a.choice.get("id", -1)
	var packet := {"epoch": sim.room.epoch, "scene": a.scene_version, "seq": a.command_sequence + 1, "action": action}
	packet.merge(fields, true)
	return sim.command(a.id, packet)


func place(a: CooperativeActor, world: String, at: Vector2) -> void:
	var p := CampusGeometry.to_scene(CampusData.rooms().get(world), at)
	sim.travel(a, world, {"position": [p.x, 0.05, p.y], "yaw": 0.0, "pitch": 0.0})
	sim.gameplay.prepare(a)


func run() -> void:
	await starting_gifts()
	await fresh()
	delayed_exam_commands()
	await fresh()
	transactions()
	transport_ordering()
	lobby_reconnect()
	await fresh()
	await world_loot()
	await fresh()
	personal_rest()
	await fresh()
	stack_transactions()
	await fresh()
	persistence()
	await fresh()
	patrol_responsibility()
	await fresh()
	patrol_last_target()
	await fresh()
	anomaly_continuity()
	await fresh()
	await mobility()
	await fresh()
	administrative_lift()
	await fresh()
	whitelist()
	await fresh()
	portal()
	await fresh()
	car()
	await fresh()
	cyber()
	await fresh()
	dismissal()
	await fresh()
	international()
	sim.queue_free()
	await process_frame
	print("LAN AUTHORITY: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func delayed_exam_commands() -> void:
	var student := sim.actor("b")
	student.entrance_exam().prepare()
	for action: String in ["exam_start", "exam_submit", "exam_wake"]:
		check(command(student, action).get("ok", false), "complete the original exam transaction")
	var finished := student.entrance_exam().capture().duplicate(true)
	check(finished.phase == "done" and not sim.exam_pending(), "the team has left the opening exam")
	for action: String in ["exam_start", "exam_submit", "exam_wake"]:
		check(command(student, action).get("ok", false) and student.entrance_exam().capture() == finished,
			"a delayed exam transition after hand-in is a harmless acknowledgement")
	for action: String in ["exam_answer", "exam_peek", "exam_unknown"]:
		check(not command(student, action).get("ok", false) and student.entrance_exam().capture() == finished,
			"no answer, peek or unknown command is accepted after grading")


func starting_gifts() -> void:
	var room := CooperativeRoom.new()
	room.add_member("a", "host", true, true)
	room.add_member("b", "guest")
	room.add_member("c", "guest")
	for id: String in room.members: room.ready(id, true, "tech")
	room.begin("gift-fixture")
	for id: String in room.members: room.loaded(id)
	sim = CooperativeSimulation.new()
	root.add_child(sim)
	# With this seed the second member wins the natural chance and the third misses.
	sim.setup(room, 23)
	var host := sim.actor("a")
	var guest := sim.actor("b")
	var other := sim.actor("c")
	check((host.feature(&"story.wuda_kid") as WudaKidModule).via == "menu" and (guest.feature(&"story.wuda_kid") as WudaKidModule).via == "chance" and not other.bag().has("torch"), "each player's menu unlock or natural roll grants only their own flashlight")
	var before_cost := guest.school().san
	sim.gameplay.apply_result(guest, {"san": -5})
	check(is_equal_approx(guest.school().san, before_cost - 4.25) and is_equal_approx(other.school().san, before_cost), "an easy-mode personal interaction charges only the acting student")
	for actor: CooperativeActor in [host, guest]:
		check(actor.bag().hot[0] == "torch" and actor.bag().has("phone") and actor.talent().id == "tech", "the light is equipped alongside the selected talent and its equipment")
	var guest_uid := String(sim.state_for("b").items.torch)
	check(not guest_uid.is_empty() and guest_uid != sim.state_for("a").items.torch, "the authority assigns distinct usable flashlights")
	sim.gameplay.personal(guest, 3)
	room.disconnect_member("b")
	sim.gameplay.personal(guest, 6)
	room.reconnect("b")
	var gift := guest.feature(&"story.wuda_kid") as WudaKidModule
	check(not gift.told and is_equal_approx(gift.t, 3), "the personal reminder waits for connected play")
	sim.gameplay.personal(guest, 3)
	sim.gameplay.personal(guest, 6)
	check(gift.told and guest.events.filter(func(e: Dictionary) -> bool: return e.get("text") == WudaKidModule.LINE).size() == 1 and not host.events.any(func(e: Dictionary) -> bool: return e.get("text") == WudaKidModule.LINE), "the six-second reminder appears once and only to its owner")
	check(sim.inventory.drop(guest, "torch"), "the owner can drop their starting flashlight")
	var checkpoint := sim.capture()
	check(CooperativeValidation.validate(checkpoint).is_empty(), "the gifted team's checkpoint is valid")
	sim.restore(checkpoint)
	check(not guest.bag().has("torch") and gift.told and sim.inventory.ground.any(func(e: Dictionary) -> bool: return e.uid == guest_uid), "restoring keeps the same dropped instance and does not repeat the grant or reminder")


func transactions() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	b.pose = a.pose.duplicate(true)
	a.bag().add("pill")
	sim.inventory.reconcile(a)
	var packet := {"epoch": sim.room.epoch, "scene": a.scene_version, "seq": 20, "action": "give", "to": "b", "item": "pill", "member": "b"}
	check(sim.command("a", packet).get("ok", false), "verified sender can transfer its own item")
	check(sim.command("a", packet).get("ok", false), "duplicate transaction returns cached result")
	check(b.bag().has("pill") and not a.bag().has("pill"), "identity field cannot change actual sender or duplicate item")
	check(not command(b, "item", {"item": {"unexpected": true}}).get("ok", false), "malformed typed command rejected without exception")
	check(not command(b, "pickup", {"uid": []}).get("ok", false), "malformed ground ID rejected without exception")
	check(not command(b, "interact", {"scene": {}}).get("ok", false), "malformed scene version rejected before numeric conversion")
	check(not command(b, "debug_recover").get("ok", false) and not sim.room.debug_run, "guest cannot mutate debug state")
	check(not command(a, "ending_request").get("ok", false), "forged ending without qualification rejected")
	check(not command(a, "item", {"item": "pill", "epoch": "old"}).get("ok", false), "old room epoch rejected")
	check(not command(a, "item", {"item": "pill", "scene": 0}).get("ok", false), "stale scene command rejected")
	var input := {"epoch": sim.room.epoch, "seq": 100, "scene": a.scene_version, "x": 20, "y": 0, "yaw": 0, "pitch": 0, "run": true}
	sim.input(a.id, input)
	check(a.input_sequence < 100, "overspeed movement rejected")
	a.bag().add("key")
	sim.inventory.reconcile(a)
	var key: String = sim.inventory.owners[a.id]["key"]
	check(sim.inventory.drop(a, "key"), "key drops with unique ID")
	check(not sim.inventory.pickup(b, key, func(_p: CooperativeActor, _e: Dictionary) -> bool: return false), "occluded item cannot be picked up")
	for i in InventoryModule.GROUND_MAX - sim.inventory.ground.size():
		sim.inventory.serial += 1
		sim.inventory.ground.append({"uid": "item-%d" % sim.inventory.serial, "id": "coin", "world": "teach1", "x": 0.0, "y": 0.05, "z": 0.0})
	var held := b.bag().bag.duplicate()
	sim.inventory.recover(b)
	check(b.bag().bag.is_empty() and sim.inventory.stash.size() == held.size() + 1, "departure preserves the items and the backpack when ground is full")
	sim.inventory.ground.pop_back()
	sim.inventory.reconcile(a)
	check(sim.inventory.ground.size() == InventoryModule.GROUND_MAX and sim.inventory.stash.size() == held.size(), "protected overflow returns when a slot opens")
	check(CooperativeValidation.validate(sim.capture()).is_empty(), "overflow ownership save validates")


func world_loot() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	var stock := a.bag().pickup_entries("teach1")
	var site: String = a.bag().pending_loot.find_key("hw")
	check(not site.is_empty() and stock == b.bag().pickup_entries("teach1") and not stock.any(func(e: Dictionary) -> bool: return e.id == "hw"),
		"the authority stocks one shared but hidden student drawer")
	if site.is_empty(): return
	var homework: Vector3 = CampusLoot.sites(CampusData.layout("teach1"), CampusData.campus())[site]
	var look := Vector3(0.0, homework.y + .04 - .05 - CameraMotion.EYE, 1.0)
	var pose := {"position": [homework.x, .05, homework.z - 1.0], "yaw": PI, "pitch": atan2(look.y, look.z)}
	for actor: CooperativeActor in [a, b]:
		sim.travel(actor, "teach1", pose)
	await physics_frame
	var before := sim.capture()
	sim.restore(before)
	await physics_frame
	check(a.bag().pickup_entries("teach1") == stock and b.bag().pickup_entries("teach1") == stock, "unclaimed loot is unchanged across a cooperative checkpoint")
	command(a, "interact")
	command(b, "interact")
	check(a.bag().searching() and not b.bag().searching(), "only one player can search a student drawer at a time")
	sim.inventory.tick_search(a, a.bag().search_seconds() + .01, a.point(CampusData.rooms()))
	check(a.bag().pickup_entries("teach1").size() == stock.size() + 1 and a.bag().pickup_entries("teach1") == b.bag().pickup_entries("teach1"),
		"a completed drawer search reveals one item to both players")
	command(a, "interact")
	command(b, "interact")
	check(a.bag().has("hw") and not b.bag().has("hw") and not b.bag().pending_loot.has(site), "the real interaction awards a shared site to only one player")
	var after := sim.capture()
	check(CooperativeValidation.validate(after).is_empty(), "a collected world item gets a valid inventory instance ID")
	sim.restore(after)
	check(a.bag().has("hw") and not b.bag().pending_loot.has(site), "a claimed site does not return on cooperative restore")
	var sites: Array = CampusData.layout("admin5").loot_sites
	var drawer: Dictionary = sites[sites.find_custom(func(site: Dictionary) -> bool: return site.get("fixed") == "key")]
	var feet := CampusLoot.point(drawer.stand)
	var delta := CampusLoot.point(drawer.handle) - (feet + Vector3.UP * CameraMotion.EYE)
	pose = {"position": drawer.stand.duplicate(), "yaw": atan2(-delta.x, -delta.z), "pitch": atan2(delta.y, Vector2(delta.x, delta.z).length())}
	for actor: CooperativeActor in [a, b]:
		sim.travel(actor, "admin5", pose)
	await physics_frame
	var tray: Dictionary = drawer.parts[0]
	var blocking := LootFixtures._pose(tray, true) * CampusLoot.point(tray.bounds)
	b.pose["position"] = [blocking.x, 0.0, blocking.z]
	command(a, "interact")
	check(not a.bag().open_loot_sites.has(drawer.id), "a drawer cannot be pulled through a teammate")
	b.pose["position"] = drawer.stand.duplicate()
	command(a, "interact")
	check(b.bag().open_loot_sites.has(drawer.id) and not a.bag().has("key") and not b.bag().has("key"),
		"opening the principal drawer exposes its key to the team")
	var opened := sim.capture()
	check(CooperativeValidation.validate(opened).is_empty(), "a room checkpoint accepts the shared opened drawer")
	var malformed := opened.duplicate(true)
	malformed["items"]["containers"]["pending_loot"][drawer.id] = 12
	check(not CooperativeValidation.validate(malformed).is_empty(), "reject malformed shared supplies before binding the drawer")
	sim.restore(opened)
	delta = LootFixtures.handle_position(drawer, true) - (feet + Vector3.UP * CameraMotion.EYE)
	b.pose["yaw"] = atan2(-delta.x, -delta.z)
	b.pose["pitch"] = atan2(delta.y, Vector2(delta.x, delta.z).length())
	await physics_frame
	command(b, "interact")
	check(not a.bag().open_loot_sites.has(drawer.id) and a.bag().pending_loot.get(drawer.id) == "key",
		"a teammate can push the shared drawer closed and leave the key inside")
	a.pose["yaw"] = pose.yaw
	a.pose["pitch"] = pose.pitch
	await physics_frame
	command(a, "interact")
	check(b.bag().open_loot_sites.has(drawer.id), "the host can reopen the drawer for the whole team")
	delta = CampusLoot.point(drawer.point) + Vector3.UP * .04 - (feet + Vector3.UP * CameraMotion.EYE)
	for actor: CooperativeActor in [a, b]:
		actor.pose["yaw"] = atan2(-delta.x, -delta.z)
		actor.pose["pitch"] = atan2(delta.y, Vector2(delta.x, delta.z).length())
	await physics_frame
	command(a, "interact")
	command(b, "interact")
	check(a.bag().has("key") and not b.bag().has("key") and not sim.inventory.current_uid(a.id, "key").is_empty(),
		"two teammates aiming at the same restored key claim one persistent instance")


func stack_transactions() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	b.pose = a.pose.duplicate(true)
	a.bag().add("key")
	sim.inventory.reconcile(a)
	var position := BagPacking.stack_key("key", 0)
	var key_uid := sim.inventory.current_uid(a.id, "key")
	var last_cell := a.bag().capacity() - 1
	check(command(a, "bag_move", {"item": "key", "uid": key_uid, "cell": last_cell, "rotated": false}).get("ok", false)
		and a.bag().placements()[position] == [last_cell, false], "the host accepts a legal backpack move")
	check(not command(b, "bag_move", {"item": "key", "uid": key_uid, "cell": last_cell, "rotated": false}).get("ok", false)
		and not command(a, "bag_move", {"item": "key", "uid": key_uid, "cell": last_cell + 1, "rotated": false}).get("ok", false),
		"the host rejects another player's tile and out-of-range cells")

	var legacy := sim.capture()
	for person: Dictionary in legacy.actors.values():
		person.session.modules["items.bag"].data.erase("counts")
		person.session.modules["items.bag"].data.erase("positions")
		person.session.modules["items.bag"].data.erase("separate")
		person.session.modules["items.bag"].data.erase("layout")
		person.session.modules["items.bag"].data.erase("pack")
		person.session.modules["items.bag"].data.erase("pack_uid")
	check(CooperativeValidation.validate(legacy).is_empty(), "old cooperative saves without counts retain their single-instance format")
	sim.restore(legacy)
	check(a.bag().count("key") == 1 and sim.inventory.current_uid(a.id, "key") == key_uid, "restoring an old save preserves the key and its original UID")
	for i in 3: a.bag().add("pill")
	b.bag().add("pill")
	sim.inventory.reconcile(a)
	sim.inventory.reconcile(b)
	var initial: Array = sim.inventory.owners[a.id]["pill"].duplicate()
	var other := sim.inventory.current_uid(b.id, "pill")
	check(initial.size() == 3 and sim.state_for(a.id)["item_units"]["pill"] == initial, "the three tiles expose three distinct UIDs")
	var packet := {"epoch": sim.room.epoch, "scene": a.scene_version, "seq": 20, "action": "give", "item": "pill", "uid": initial[0], "to": b.id}
	check(sim.command(a.id, packet).get("ok", false) and sim.command(a.id, packet).get("ok", false), "repeating an acknowledged stacked transfer returns its receipt")
	check(a.bag().count("pill") == 2 and b.bag().count("pill") == 2 and sim.inventory.owners[b.id]["pill"] == [other, initial[0]], "giving into an existing stack moves exactly the advertised unit")
	check(not command(a, "give", {"item": "pill", "uid": initial[0], "to": b.id}).get("ok", false) and not command(a, "drop", {"item": "pill", "uid": initial[0]}).get("ok", false), "a new command with an already moved UID cannot give or drop the next unit")
	var free_cell := int(BagPacking.find_space(a.bag().placements(), "pill:new", a.bag().capacity())[0])
	check(not command(a, "bag_move", {"item": "pill", "uid": initial[0], "cell": free_cell, "rotated": false}).get("ok", false),
		"dragging an item after it leaves the bag cannot move its replacement")
	var first_tile: Array = a.bag().placements()["pill:0"].duplicate()
	check(command(a, "bag_move", {"item": "pill", "uid": initial[2], "cell": free_cell, "rotated": false}).get("ok", false)
		and a.bag().placements()["pill:1"] == [free_cell, false] and a.bag().placements()["pill:0"] == first_tile,
		"the host moves the same surviving item after its tile index shifts")
	var data := sim.capture()
	check(CooperativeValidation.validate(data).is_empty(), "a checkpoint with stacked UID arrays passes validation")
	var corrupt := data.duplicate(true)
	corrupt["items"]["owners"][b.id]["pill"][1] = initial[1]
	check(not CooperativeValidation.validate(corrupt).is_empty(), "a duplicate UID across two stacks is rejected")
	corrupt = data.duplicate(true)
	corrupt["items"]["owners"][a.id]["pill"].pop_back()
	check(not CooperativeValidation.validate(corrupt).is_empty(), "a missing unit in the UID list is rejected")
	sim.restore(data)
	check(sim.inventory.current_uid(a.id, "pill") == initial[1] and a.bag().count("pill") == 2, "restoring a stack preserves the next usable UID")
	a.bag().set_hot(0,"pill")
	check(not command(a, "hot", {"index": 0, "item": "pill", "uid": initial[2], "stow": true}).get("ok", false)
		and a.bag().hot[0] == "pill", "a stale stow request cannot move a different pill")
	check(not command(a, "item", {"item": "pill", "uid": initial[2], "source": "hot"}).get("ok", false), "a stored copy cannot be used by a stale hand command")
	check(command(a, "item", {"item": "pill", "uid": initial[1], "source": "hot"}).get("ok", false) and a.bag().hot[0] == null,
		"using the held dose frees the hand and leaves the other unit in the pack")
	check(not command(a, "item", {"item": "pill", "uid": initial[1]}).get("ok", false) and a.bag().count("pill") == 1, "consumed UID cannot use a second unit")
	check(sim.inventory.drop(a, "pill") and a.bag().hot[0] == null and sim.inventory.ground.back()["uid"] == initial[2], "dropping the stored dose keeps its ground UID")
	check(sim.inventory.pickup(b, initial[2], func(_a, _entry): return true) and sim.inventory.owners[b.id]["pill"] == [other, initial[0], initial[2]], "pickup places the exact dropped unit into a teammate's separate cell")
	var first_cell: Array = b.bag().placements()["pill:0"].duplicate()
	check(command(b, "item", {"item": "pill", "uid": initial[0]}).get("ok", false)
		and sim.inventory.owners[b.id]["pill"] == [other, initial[2]]
		and b.bag().placements()["pill:0"] == first_cell, "using the middle tile consumes only its UID and position")
	for i in 3: b.bag().add("coin")
	a.bag().add("coin")
	sim.inventory.reconcile(a)
	sim.inventory.reconcile(b)
	check(sim.inventory.transfer(a, b, "coin") and b.bag().count("coin") == 4, "a gift adds one coin in a separate cell")
	while b.bag().slot_count() < b.bag().capacity():
		if not b.bag().add("coin"): break
	for item: String in b.bag()._items():
		if b.bag().slot_count() == b.bag().capacity(): break
		if not b.bag().has(item) and BagPacking.footprint(item) == Vector2i.ONE: b.bag().add(item)
	a.bag().add("coin")
	sim.inventory.reconcile(a)
	sim.inventory.reconcile(b)
	var spare := sim.inventory.current_uid(a.id, "coin")
	check(not sim.inventory.transfer(a, b, "coin") and sim.inventory.current_uid(a.id, "coin") == spare, "a full stack refuses a gift without losing the sender's coin")
	sim.inventory.drop(a, "coin")
	check(not sim.inventory.pickup(b, spare, func(_a, _entry): return true) and sim.inventory.ground.back()["uid"] == spare, "a full stack leaves a refused pickup on the ground")

	var coin_uids: Array = sim.inventory.owners[b.id]["coin"].duplicate()
	while sim.inventory.ground.size() < InventoryModule.GROUND_MAX:
		sim.inventory.serial += 1
		sim.inventory.ground.append({"uid": "item-%d" % sim.inventory.serial, "id": "coin", "world": "teach1", "x": 0., "y": .05, "z": 0.})
	sim.inventory.recover(b)
	data = sim.capture()
	var recovered := sim.inventory.stash.filter(func(e: Dictionary): return e.id == "coin").map(func(e: Dictionary): return e.uid)
	check(recovered == coin_uids and not b.bag().has("coin") and CooperativeValidation.validate(data).is_empty(), "full-ground recovery protects the entire stack of distinct coins in a loadable checkpoint")
	for where: String in ["ground", "stash"]:
		corrupt = data.duplicate(true)
		corrupt["items"][where][0]["quantity"] = 2
		check(not CooperativeValidation.validate(corrupt).is_empty(), "a single %s UID cannot represent multiple items" % where)
	sim.restore(data)
	check(sim.inventory.stash.size() == data["items"]["stash"].size(), "pending stacked recovery survives host restart")
	# The oldest coin is in legacy reserve while all usable cells are occupied.
	var full_cells := a.bag().capacity()
	a.bag().bag = ["coin"]
	a.bag().counts = {"coin": full_cells + 1}
	a.bag()._placements = {"coin:0": [BagPacking.RESERVE_START, false]}
	for cell in full_cells:
		a.bag()._placements[BagPacking.stack_key("coin", cell + 1)] = [cell, false]
	a.bag().hot = [null, null]
	a.talent().pick("tech")
	sim.room.members[a.id]["talent"] = "tech"
	sim.inventory.reconcile(a)
	var coins: Array = sim.inventory.owners[a.id]["coin"].duplicate()
	var before := sim.capture()
	check(CooperativeValidation.validate(before).is_empty(), "a full grid survives validation before a bound phone is restored")
	sim.restore(before)
	check(a.bag().has("phone") and a.bag().count("coin") == full_cells + 1 and a.bag().hot[0] == "phone"
		and int(a.bag().placements()["coin:0"][0]) == BagPacking.RESERVE_START
		and sim.inventory.owners[a.id]["coin"] == coins
		and CooperativeValidation.validate(sim.capture()).is_empty(), "recovering a two-cell phone into a free hand preserves every coin UID")


func personal_rest() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	a.school().san = 40.0
	b.school().san = 40.0
	var before := sim.calendar.tsec
	var f := sim.shared[&"campus.facilities"] as FacilitiesModule
	sim.gameplay.prepare(a)
	f.rest("wash")
	sim.gameplay.drain(a, "facilities")
	check(a.school().san > 40.0 and b.school().san == 40.0 and sim.calendar.tsec == before, "rest immediately restores only the user and leaves the shared clock alone")
	var rested := a.school().san
	f.rest("wash")
	sim.gameplay.drain(a, "facilities")
	check(a.school().san == rested, "the personal rest cooldown prevents repeatedly farming SAN")
	sim.gameplay.prepare(b)
	f.rest("wash")
	sim.gameplay.drain(b, "facilities")
	check(b.school().san > 40.0 and sim.calendar.tsec == before, "one student's cooldown cannot block a teammate's rest")
	a.bag().add("coin")
	f._pending = {"kind": "meal"}
	sim.gameplay._choice(a, "facilities", {"text": "吃饭", "labels": ["吃", "取消"]})
	var san := a.school().san
	command(a, "choice", {"index": 0})
	check(not a.bag().has("coin") and a.school().san > san and sim.calendar.tsec == before, "a personal meal charges and heals once without waiting for a vote")
	check(CooperativeValidation.validate(sim.capture()).is_empty(), "individual cooldowns are valid checkpoint state")


func persistence() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	place(a, "lab3", Vector2(500, 500))
	a.bag().add("phone")
	var phone := a.feature(&"phone.network") as PhoneModule
	phone.connection = {"x": 500.0, "y": 500.0}
	phone.terminal_open = true
	a.terminal = true
	sim.lease("terminal", a.id)
	sim.gameplay.termination_owner = a.id
	phone.termination = {"status": "accepted", "requestId": "%s:%d:shutdown" % [phone.run_seed, phone.attempt_id], "remaining": 532.0}
	sim.gameplay.prepare(b)
	(sim.shared[&"story.routes"] as RoutesModule).hacked = true
	(sim.shared[&"story.routes"] as RoutesModule).data_synced = true
	(sim.shared[&"story.routes"] as RoutesModule).face_open()
	sim.gameplay.drain(b, "routes")
	sim.patrol.report(a)
	for actor: CooperativeActor in sim.actors.values(): sim.inventory.reconcile(actor)
	var state: Dictionary = JSON.parse_string(JSON.stringify(sim.capture()))
	var why := CooperativeValidation.validate(state)
	check(why.is_empty(), "active terminal/quiz/report save validates: " + why)
	if not why.is_empty(): return
	var id := int(b.choice["id"])
	state["room"]["tick"] = 424
	var restored := CooperativeSimulation.new()
	root.add_child(restored)
	var reordered := CooperativeRoom.new()
	reordered.host_id = "a"
	reordered.phase = "playing"
	reordered.members = {"b": sim.room.members["b"].duplicate(true), "a": sim.room.members["a"].duplicate(true)}
	restored.setup(reordered, 99)
	restored.restore(state)
	check(restored.room.members["a"]["seat"] == a.own_seat and restored.room.members["b"]["seat"] == b.own_seat, "checkpoint seats belong to stable members regardless of dictionary order")
	check(restored.room.tick == 424, "saved participation keeps a continuous simulation timeline across new epochs")
	check(restored.actor("a").terminal and (restored.actor("a").feature(&"phone.network") as PhoneModule).connection != null, "terminal connection restores")
	check(restored.actor("b").choice["id"] == id and not (restored.shared[&"story.routes"] as RoutesModule)._pending.is_empty(), "pending quiz answer handler restores")
	check(restored.patrol.reports.size() == 1 and restored.gameplay.termination_owner == "a", "pending report and global countdown owner restore")
	restored.queue_free()
	var store := CooperativeStore.new()
	store.path = "user://lan-tests/slot.json"
	store.validator = CooperativeValidation.validate
	var credentials := {"a".sha256_text(): "a", "b".sha256_text(): "b"}
	check(store.write(state, credentials).is_empty(), "isolated cooperative slot writes")
	check(store.write(state, credentials).is_empty(), "second write retains backup")
	var broken := state.duplicate(true)
	broken["actors"]["a"]["runtime"]["phone.network"]["connection"] = {"x": "bad"}
	check(not CooperativeValidation.validate(broken).is_empty(), "corrupt pending phone connection rejected before restore")
	var file := FileAccess.open(store.path, FileAccess.WRITE)
	file.store_string("{truncated")
	file.close()
	check(not store.read().has("error"), "truncated primary loads validated backup")
	for suffix: String in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(store.path + suffix): DirAccess.remove_absolute(store.path + suffix)


func patrol_responsibility() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	sim.patrol.permanent[a.id] = "missed-inspection"
	sim.patrol.target = a.id
	sim.patrol.main.pat["locked"] = true
	sim.patrol.main.pat["lock"] = 0.8
	sim.patrol.synchronize(sim.actors)
	check(a.watcher().pat["permanent"] and not b.watcher().pat["permanent"], "absence responsibility is personal")
	check(a.watcher().pat["locked"] and not b.watcher().pat["locked"] and b.watcher().pat["lock"] == 0.0, "lock progression is not copied to unrelated member")
	place(b, "dorm1", Vector2(150, 150))
	b.school().tsec = 1350
	sim.gameplay.prepare(b)
	check(not b.watcher().eligible(), "ordinary night dorm entry is exempt")
	sim.patrol.report(b)
	var point: Dictionary = sim.patrol.reports.back()["signal"]["point"].duplicate()
	b.pose["position"][0] += 5
	check(sim.patrol.reports.back()["signal"]["point"] == point, "wireless report freezes observed coordinates")
	place(b, "teach1", Vector2(1100, 1850))
	b.school().change_san(-10.0)
	var evidence: Dictionary = sim.patrol.reports.back()
	check(evidence["member"] == b.id and evidence["signal"].get("kind") == "san" and evidence["signal"]["point"]["scene"] == "teach1", "host authority reports the injured member's area from actual SAN loss")
	var pending_count := sim.patrol.reports.size()
	b.school().change_san(-0.2)
	check(sim.patrol.reports.size() == pending_count, "a persistent drain doesn’t flood the cooperative patrol queue")
	sim.patrol.lockers[a.id] = {"teach1:1:1": {"scene": "teach1", "c": 1, "r": 1, "ttl": 3.0}}
	sim.patrol.synchronize(sim.actors)
	check(b.watcher().pat["lockerMemory"].is_empty(), "another member's locker evidence is private to its target")


func patrol_last_target() -> void:
	var holder := sim.actor("a")
	var ordinary := sim.actor("b")
	holder.wuda_kid().on = true
	ordinary.wuda_kid().on = false
	var patrol := sim.patrol
	var here := patrol.main.position()
	var contexts := {}
	for a: CooperativeActor in [holder, ordinary]:
		place(a, here["scene"], Vector2(here["x"], here["y"]))
		contexts[a.id] = CooperativeContext.patrol(a)
		contexts[a.id].merge({"need_where": "教室", "night": false, "on_leave": false, "excused": false, "calm": 0.0, "inspection_room": "", "viol": 0.0}, true)
		a.watcher().set_context(contexts[a.id])
	patrol.permanent[holder.id] = "missed-inspection"
	patrol.report(holder)
	patrol.sense(holder, {"kind": "sprint", "point": here, "remaining": 12.0})
	patrol.step(0.0, sim.actors, contexts, sim.room.members)
	check(patrol.target == ordinary.id and patrol.reports.is_empty(), "even nose to nose, a cited holder's sightings and personal evidence yield to an ordinary teammate")
	var normal_speed := patrol.main.chase_speed()
	sim.room.disconnect_member(ordinary.id)
	patrol.step(0.0, sim.actors, contexts, sim.room.members)
	check(patrol.target == holder.id and is_equal_approx(patrol.main.chase_speed(), normal_speed * 0.94), "last connected holder becomes a normal target, with a six percent easy chase slowdown")
	holder.fate().diff = "hard"
	contexts[holder.id]["chase_speed_mul"] = CooperativeContext.patrol(holder)["chase_speed_mul"]
	patrol.step(0.0, sim.actors, contexts, sim.room.members)
	check(is_equal_approx(patrol.main.chase_speed(), normal_speed * 0.92), "hard pursuit and lift interception use the eight percent slower speed")
	patrol.main.pat.merge({"locked": true, "lock": 1.0, "near": true, "warning": 0.0, "safety": 0.0, "afterBlink": 0.0}, true)
	var caught := patrol.step(0.01, sim.actors, contexts, sim.room.members)
	check(caught.any(func(e: Dictionary) -> bool: return e.kind == "kill" and e.member == holder.id), "a last surviving holder can still be caught at close range")
	sim.room.reconnect(ordinary.id)
	patrol.main.pat["doorRush"] = {"host": "teach", "floor": 1, "scene": "teach1", "x": 0.0, "y": 0.0, "eta": 2.5}
	patrol.main.pat["wirelessSignal"] = {"point": here, "remaining": 3.0, "locker": null}
	patrol.main.use_sense({"kind": "san", "point": here, "remaining": 15.0})
	# A connected ordinary player in a car or a private world has no patrol context.
	var hidden := {holder.id: contexts[holder.id]}
	var released := patrol.step(0.01, sim.actors, hidden, sim.room.members)
	check(patrol.target.is_empty() and not patrol.main.pat["locked"] and patrol.main.pat["doorRush"] == null and patrol.main.pat["wirelessSignal"] == null and patrol.main.pat["sense"] == null and not released.any(func(e: Dictionary) -> bool: return e.kind == "kill"), "a rejoining out-of-reach teammate interrupts the holder's chase and lift interception before contact")
	contexts[ordinary.id].merge({"seated": true, "at_seat": true}, true)
	patrol.step(0.0, sim.actors, contexts, sim.room.members)
	check(patrol.target.is_empty(), "a seated ordinary teammate protects the holder without revealing themselves")
	ordinary.wuda_kid().on = true
	patrol.step(0.0, sim.actors, contexts, sim.room.members)
	check(patrol.target == holder.id, "when everyone has the gift, ordinary patrol evidence still selects a target")


func mobility() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	place(a, "lab3", Vector2(500, 500))
	await physics_frame
	check(sim.physics.bodies[a.id].get_world_3d() == sim.physics.bodies[b.id].get_world_3d() and sim.physics.bodies[a.id].global_position.distance_to(sim.physics.bodies[b.id].global_position) > 3.0, "region-local positions map into one shared school physics space")
	a.input = {"x": 1.0, "y": 0.0, "yaw": 0.0, "pitch": 0.0, "run": true}
	a.input_age = 1.0
	sim.tick(1.0 / 60.0)
	check(a.input["x"] == 0.0 and not a.running, "lost movement packets cannot cause endless sprint")
	var body := a.feature(&"body.injury") as BodyModule
	body.fall = {"t": 0.1}
	a.input["x"] = 1
	var before := a.pose.duplicate(true)
	sim.physics.advance(a, 0.1)
	check(a.pose["position"] == before["position"], "vault animation blocks authoritative movement")
	body.fall = null
	sim.gameplay._choice(a, "day", {"text": "test", "labels": ["answer"]})
	var bbefore := b.school().active_seconds
	sim.tick(0.2)
	check(b.school().active_seconds > bbefore, "one personal modal never freezes teammate")


func administrative_lift() -> void:
	var legacy := sim.capture()
	legacy.gameplay.lifts.lifts.erase("admin")
	legacy.gameplay.lift_engines.erase("admin")
	legacy.gameplay.lift_riders.erase("admin")
	for host: String in legacy.gameplay.lift_engines:
		legacy.gameplay.lift_engines[host].lifts.erase("admin")
	check(CooperativeValidation.validate(legacy).is_empty(), "old two-lift cooperative save remains valid")
	sim.restore(legacy)
	var a := sim.actor("a")
	var b := sim.actor("b")
	var engine: ElevatorModule = sim.gameplay.lift_engines.admin
	var hall := engine.world("admin1", 1.2, 0.0)
	place(a, "admin1", hall)
	engine.use_at("admin1", hall)
	for i in 90: sim.gameplay._lift_tick(1.0 / 60.0)
	check(engine.door_amount("admin", 1) > .9, "the new call button works after migration")
	place(a, "admin1", engine.world("admin1", -1.2, -.35))
	place(b, "admin1", engine.world("admin1", -1.2, .35))
	sim.gameplay._lift_tick(.1)
	engine.ride.rare = false
	engine.press(5, "admin1", a.pose)
	for i in 105: sim.gameplay._lift_tick(1.0 / 60.0)
	check(a.location() == "lift_admin" and b.location() == "lift_admin", "both players board the same car")
	var moving: Dictionary = JSON.parse_string(JSON.stringify(sim.capture()))
	var reason := CooperativeValidation.validate(moving)
	check(reason.is_empty(), "in-flight elevator checkpoint validates " + reason)
	sim.restore(moving)
	for i in 420: sim.gameplay._lift_tick(1.0 / 60.0)
	check(a.location() == "admin5" and b.location() == "admin5", "both riders resume on the selected floor")


func whitelist() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	a.bag().add("usb")
	place(a, "lab3", Vector2(500, 500))
	sim.gameplay.apply_result(a, {"terminal": true})
	check((b.feature(&"story.routes") as RoutesModule).hacked, "host terminal writes shared whitelist")
	place(b, "admin3", Vector2(500, 500))
	sim.gameplay.apply_result(b, {"terminal": true})
	var form := b.feature(&"school.admin_form") as AdminForm
	for index in AdminForm.QUESTIONS:
		check(not (a.feature(&"story.routes") as RoutesModule).data_synced and b.choice.get("source") == "admin_form" and form.current_index() == index,
			"admin verification remains personal and blocks shared sync until submission")
		if form.current_index() != index: return
		check(command(b, "choice", {"index": form.option_order(index).find(0)}).get("ok", false),
			"the host accepts the current admin verification answer")
	check(b.choice.get("source")=="access_code","the authority requires a code")
	command(b,"choice",{"index":0,"digits":"0"})
	check(b.choice.get("source")=="access_code","bad code keeps the prompt open")
	var prompt: Dictionary = JSON.parse_string(JSON.stringify(sim.capture()))
	var reason := CooperativeValidation.validate(prompt)
	check(reason.is_empty(), "a password retry can be saved " + reason)
	var bad := prompt.duplicate(true)
	bad.actors.b.choice.channel = "other"
	check(not CooperativeValidation.validate(bad).is_empty(), "restored keypads require a real sync channel")
	var before := String((a.feature(&"story.routes") as RoutesModule).access.code)
	sim.restore(prompt)
	check(b.choice.get("source") == "access_code" and (b.feature(&"story.routes") as RoutesModule).access.code == before,
		"authority restores both the prompt and the original code")
	command(b,"choice",{"index":0,"digits":(a.feature(&"story.routes") as RoutesModule).access.code})
	check((a.feature(&"story.routes") as RoutesModule).data_synced, "teammate can perform second shared route step")
	for p: CooperativeActor in [a, b]: place(p, "out", (CampusGeometry.gate_center(CampusData.campus(), "w") + Vector2(1,2)))
	sim.gameplay.apply_result(a, {"gate": "w"})
	var route := sim.shared[&"story.routes"] as RoutesModule
	for i in 3:
		var question: Dictionary = RoutesModule.QUESTIONS[route.face_quiz["order"][int(route.face_quiz["done"])]]
		check(command(a, "choice", {"index": int(question["answer"])}).get("ok", false), "shared gate answer %d" % i)
	command(a, "choice", {"index": 0})
	check(sim.room.phase == "playing" and a.fate().ended == "face" and b.fate().ended.is_empty(), "the gate ends only the student who chose to leave")
	check(sim.room.members.a.state == "escaped" and not sim.physics.bodies.has("a"), "the escaped student no longer collides in campus")
	place(b, "teach1", Vector2(500, 500))
	check(command(a, "spectate", {"target": "b"}).get("ok", false), "the escaped host can spectate a playing teammate")
	place(b, "out", (CampusGeometry.gate_center(CampusData.campus(), "w") + Vector2(1,2)))
	command(b, "interact")
	command(b, "choice", {"index": 0})
	check(sim.room.phase == "ended" and b.fate().ended == "face", "a teammate can use the shared verification at the gate and leave later")


func portal() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	var f := sim.shared[&"campus.facilities"] as FacilitiesModule
	f.portal["diary"] = true
	for row: Array in [["lab2", [1]], ["lab4", [2]], ["lab5", [1, 2, 0]]]:
		place(a, row[0], Vector2(500, 500))
		for answer: int in row[1]:
			sim.gameplay.apply_result(a, {"facility": ["K", 0, 0]})
			command(a, "choice", {"index": answer})
	check(f.portal["sketch"], "three floors' real blueprint questions produce shared sketch")
	for p: CooperativeActor in [a, b]: place(p, "lab1", Vector2(500, 500))
	for item: String in FacilitiesModule.PORTAL_PARTS:
		b.bag().add(item)
		sim.inventory.reconcile(b)
		check(command(b, "give", {"item": item, "to": "a"}).get("ok", false), "route material transfer " + item)
	sim.gameplay.prepare(a)
	sim.gameplay.apply_result(a, {"facility": ["K", 0, 0]})
	command(a, "choice", {"index": 0})
	check(f.portal["open"], "materials are atomically assembled")
	for item: String in FacilitiesModule.PORTAL_PARTS: check(not a.bag().has(item) and not b.bag().has(item), "material consumed once " + item)
	f.portal_ask()
	sim.gameplay.drain(a, "facilities")
	command(a, "choice", {"index": 0})
	check(a.fate().ended == "portal" and b.fate().ended.is_empty(), "the portal only settles the person who walks into it")
	sim.gameplay.prepare(b)
	sim.gameplay.apply_result(b, {"facility": ["K", 0, 0]})
	command(b, "choice", {"index": 0})
	check(sim.room.phase == "ended" and b.fate().ended == "portal", "the assembled portal remains usable by a teammate")


func car() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	for p: CooperativeActor in [a, b]: place(p, "garage1", Vector2(500, 500))
	var garage := sim.shared[&"garage.world"] as GarageModule
	var spot := garage.car_right_cell().split(":")
	sim.gameplay._start_car(a)
	check(a.vehicle and not b.vehicle and garage.driving(), "a driver can leave while the other player stays on foot")
	sim.gameplay.apply_result(b, {"car": [int(spot[0]), int(spot[1])]})
	check(b.vehicle and sim.gameplay.passengers == ["a", "b"], "interacting with the stationary car lets a teammate opt in")
	for i in 6000:
		if garage.chase == null: break
		var d: Dictionary = garage.chase
		if i == 480:
			var point: Dictionary = JSON.parse_string(JSON.stringify(sim.capture()))
			var reason := CooperativeValidation.validate(point)
			check(reason.is_empty(), "moving vehicle checkpoint validates " + reason)
			sim.restore(point)
			check(garage.driving() and garage.chase.route.seed == d.route.seed
				and is_equal_approx(garage.chase.distance, d.distance) and sim.gameplay.driver == "a"
				and sim.gameplay.passengers == ["a", "b"], "resume the same road with the same driver and passenger")
		var axis: Vector2 = preload("res://tests/support/chase_driver.gd").axis(d)
		a.input["x"] = axis.x
		a.input["y"] = axis.y
		sim.gameplay._garage_tick(1.0 / 60.0)
	check(sim.room.phase == "ended" and a.fate().ended == "car" and b.fate().ended == "car", "the chase settles its occupants directly")
	check(not a.vehicle and not b.vehicle and sim.gameplay.driver.is_empty(), "successful chase releases its vehicle state")



func cyber() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	place(a, "lab3", Vector2(500, 500))
	a.bag().add("phone")
	sim.gameplay.prepare(a)
	var phone := a.feature(&"phone.network") as PhoneModule
	phone.acquire()
	phone.device["network"] = true
	phone.device["wireless"]["status"] = "complete"
	phone.device["download"] = {"status": "complete", "elapsed": 60.0, "target": 60.0}
	check(phone.open_terminal(500, 500), "prepared phone opens maintenance terminal")
	sim.gameplay.drain(a, "phone")
	var helper := preload("res://tests/support/test_suite.gd").new(self)
	for line: String in helper._solve_lines(phone.puzzle): command(a, "terminal", {"line": line})
	check(phone.termination["status"] == "accepted", "real terminal commands submit shutdown")
	a.fate().wakes = StoryModule.MAX_WAKES
	sim.gameplay.kill(a, "测试死亡", "vignette", "san")
	sim.gameplay.shared_tick(300)
	check(phone.termination["remaining"] == 300, "operator death does not freeze shared countdown")
	sim.gameplay.shared_tick(300)
	check(sim.gameplay.cyber_unlocked and b.fate().ended.is_empty() and a.fate().dead, "shutdown unlocks an exit without forcing the survivor to leave")
	place(b, "out", CampusGeometry.gate_center(CampusData.campus(), "n"))
	command(b, "interact")
	check(b.fate().ended == "cyber" and sim.room.phase == "ended", "the survivor can use the released north gate")


func dismissal() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	var radio := sim.shared[&"story.broadcast"] as BroadcastModule
	var room := CampusData.rooms()["admin2"] as Dictionary
	var at := CampusGeometry.tile_center(room, BroadcastModule.STATION[0], BroadcastModule.STATION[1]) + Vector2(0, 9)
	place(a, "admin2", at)
	for id: String in ["notice1", "notice2", "notice3", "notice4"]: a.bag().add(id)
	for p: CooperativeActor in [a, b]:
		p.school().day = 2
		p.school().tsec = 1100
	radio.b["book"] = true
	radio.b["fuse"] = true
	sim.gameplay.prepare(a)
	sim.lease("broadcast", a.id)
	check(radio.use_here(), "shared broadcast station opens")
	sim.gameplay.drain(a, "broadcast")
	command(a, "choice", {"index": 3})
	for page in 4:
		command(a, "mic", {"paper": "notice%d" % (page + 1), "held": true})
		for step in 32: sim.gameplay._broadcast_tick(0.5)
	check(radio.b["phase"] == "bell", "one operator reads four real pages and starts shared bell")
	for i in 65:
		var crowd := radio.crowd()
		if not crowd.is_empty():
			for p: CooperativeActor in [a, b]: place(p, "out", Vector2(float(crowd["x"]), float(crowd["y"])))
		sim.gameplay._broadcast_tick(1)
		if sim.room.phase == "ended": break
	check(a.fate().ended == "dismissal" and b.fate().ended == "dismissal", "following the crowd lets each participating member escape")


func international() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	var visit := sim.shared[&"story.exchange"] as ExchangeModule
	visit.s["hit"] = 1
	for p: CooperativeActor in [a, b]:
		p.school().day = 2
		p.school().tsec = 600
		sim.travel(p, "out", sim.spawn("out"))
	sim.gameplay._exchange_tick(0.1)
	var lead: Vector2 = visit.members()[0]
	place(a, "out", lead)
	for lang: String in ["de", "fr"]:
		sim.gameplay.prepare(a)
		visit.use_here()
		sim.gameplay.drain(a, "exchange")
		var labels: Array = a.choice.get("labels", [])
		var pick := -1
		for i in labels.size():
			if String(labels[i]).contains(ExchangeModule.EXAM[lang]["n"]): pick = i
		command(a, "choice", {"index": pick})
		for i in ExchangeModule.QUESTIONS: command(a, "choice", {"index": int(visit._order(lang)[i])})
	check(visit.s["phase"] == "qualified", "both language examinations pass through cooperative commands")
	sim.gameplay.prepare(a)
	visit.use_here()
	sim.gameplay.drain(a, "exchange")
	for i in 2000:
		var tail: Vector2 = visit.members().back()
		for p: CooperativeActor in [a, b]: place(p, "out", tail + Vector2(4, 0))
		sim.gameplay._exchange_tick(0.25)
		if sim.room.phase == "ended": break
	check(a.fate().ended == "international" and b.fate().ended == "international", "each member who reaches the escort destination escapes")


func transport_ordering() -> void:
	var net := LanSession.new()
	root.add_child(net)
	net.room = sim.room
	net.simulation = sim
	net.connections = {2: "b"}
	var now := Time.get_ticks_msec() / 1000.0
	var fragments := LanChunks.split(sim.state_for("b"), "pending-5")
	net._awaiting[2] = {"at": now - 8.0, "started": now - 8.0, "snapshot": 5, "chunks": fragments}
	net._send_state(2, "b")
	check(net._awaiting[2]["snapshot"] == 5 and net._awaiting[2]["chunks"] == fragments, "slow loading retries original baseline rather than abandoning acknowledgement ID")
	net.transport.serving = true
	net._control(2, {"kind": "state_ack", "snapshot": 4})
	check(net._awaiting.has(2), "older acknowledgement cannot release newer snapshot")
	net._control(2, {"kind": "state_ack", "snapshot": 5})
	check(net._awaiting.is_empty(), "matching delayed acknowledgement releases pending baseline")
	net.room.revision = 4
	var older := net.room.public_state()
	older["revision"] = 3
	older["phase"] = "loading"
	net._receive_room(older)
	check(net.room.phase == "playing", "cross-channel stale lobby cannot regress playing state")
	net.transport.serving = false
	net._clock = Time.get_ticks_msec() / 1000.0 - 80.0
	net._control(1, {"kind": "notice", "text": "loading complete"})
	check(Time.get_ticks_msec() / 1000.0 - net._last_heard < 0.1, "receipt uses current wall time even when scene loading blocked the prior frame")
	net._last_heard = net._clock
	net.transport.motion_received.emit({"epoch": net.room.epoch})
	check(Time.get_ticks_msec() / 1000.0 - net._last_heard < 0.1, "motion heartbeat cannot inherit a stale frame timestamp")
	net.simulation = null
	net.room = null
	net.queue_free()


func lobby_reconnect() -> void:
	var net := LanSession.new()
	root.add_child(net)
	net.transport.serving = true
	net.room = CooperativeRoom.new()
	net.room.add_member("a", "host", true)
	net.room.add_member("b", "guest")
	net.connections = {2: "b"}
	var token := "lobby-reconnect-fixture"
	net.credentials[token.sha256_text()] = "b"
	net._peer_left(2)
	check(not net.room.members.has("b") and not net.credentials.has(token.sha256_text()), "leaving fresh lobby releases obsolete identity and credential together")
	var hello := {"wuda_armed": true, "protocol": LanProtocol.VERSION, "rules": LanProtocol.RULES, "content": net._fingerprint, "name": "guest", "token": token}
	net._accept(3, hello)
	check(net.connections.has(3) and net.room.members.size() == 2 and net.room.members[net.connections[3]].get("wuda_armed", false), "invitation rejoin with an obsolete lobby token can create a new seat")
	net.room = CooperativeRoom.new()
	net.room.add_member("a", "host", true)
	net.room.add_member("b", "saved guest")
	net.connections = {4: "b"}
	net.credentials = {token.sha256_text(): "b"}
	net._resume = {"restored": true}
	net._peer_left(4)
	check(net.room.members.has("b") and not net.room.members["b"]["connected"], "restored lobby preserves a disconnected saved student")
	net._accept(5, hello)
	check(net.connections.get(5) == "b" and net.room.members["b"]["connected"] and not net.room.members["b"].get("wuda_armed", false), "restored lobby accepts the same credential after another disconnect")
	net.queue_free()


func anomaly_continuity() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	var first := a.feature(&"anomaly.world") as AnomalyModule
	var second := b.feature(&"anomaly.world") as AnomalyModule
	first.an.merge({"id": "rain", "active": true, "t": 10.0, "acc": 4.0, "data": {"scene": "out"}}, true)
	second.cola_pending = {"seq": 3, "day": 2}
	second.clues["private"] = true
	sim.gameplay._copy_anomaly_schedule(first, second)
	second.an["acc"] = 2.0
	check(second.cola_pending == {"seq": 3, "day": 2} and second.clues.has("private"), "shared weather cannot transfer personal debts or clues")
	sim.gameplay.anomaly_owner = a.id
	sim.gameplay.anomaly_participants = [a.id, b.id]
	a.fate().wakes = StoryModule.MAX_WAKES
	sim.gameplay.kill(a, "test", "vignette", "san")
	sim.gameplay._anomaly_tick(0.1)
	check(sim.gameplay.anomaly_owner == b.id and second.active_id() == "rain" and is_equal_approx(float(second.an["t"]), 10.1), "weather continues without restarting when its scheduler owner dies")
	check(float(second.an["acc"]) < 2.0, "successor keeps personal exposure instead of inheriting dead teammate damage")
	sim.gameplay._anomaly_tick(17.0)
	check(not second.is_active(), "shared weather expires normally after owner loss")
	check(CooperativeValidation.validate(sim.capture()).is_empty(), "weather succession survives cooperative save validation")
