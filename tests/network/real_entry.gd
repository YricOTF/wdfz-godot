extends "res://tests/network/consistency.gd"
## Controlled locations/items, but every route is entered by interact/choice/item commands.
func run() -> void:
	await fresh()
	await garage_gate_walk()
	await car_entry()
	await fresh()
	whitelist_entry()
	await fresh()
	portal_entry()
	await fresh()
	internal_entry()
	await fresh()
	cyber_entry()
	await fresh()
	dismissal_entry()
	await fresh()
	international_entry()
	sim.queue_free()
	await process_frame
	print("LAN REAL-ENTRY: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func gather(world: String, at: Vector2) -> void:
	for a: CooperativeActor in sim.active_actors(): point(a, world, at)


func equip_route_backpack(a: CooperativeActor) -> void:
	var pack: Dictionary = sim.inventory.ground.front()
	check(command(a, "pickup", {"uid": pack["uid"]}).get("ok", false)
		and a.bag().worn_pack == InventoryModule.STANDARD_PACK, "take the seat backpack through the normal co-op command")


func garage_gate_walk() -> void:
	var guest := sim.actor("c")
	var lane := sim.campus()._garage_lane
	var mouth := Vector2(lane.get_center().x, lane.position.y)
	sim.travel(guest, "out", {"position": [mouth.x, .05, mouth.y - 1.3], "yaw": PI, "pitch": 0.0})
	var seq := 0
	for from_world: String in ["out", "garage1"]:
		var yaw := PI if from_world == "out" else -PI * .5
		for frame in 100:
			if guest.location() != from_world: break
			seq += 1
			sim.input(guest.id, {"epoch": sim.room.epoch, "scene": guest.scene_version, "seq": seq, "x": 0., "y": -1., "yaw": yaw, "pitch": 0., "run": false})
			await physics_frame
			sim.tick(1.0 / 60.0)
		var p: Array = guest.pose.position
		if from_world == "out":
			check(guest.location() == "garage1" and absf(p[0] - 28.5) < .2, "guest walks through the driveway gate to the basement arrival pose")
		else:
			check(guest.location() == "out" and p[2] < mouth.y and absf(p[0] - mouth.x) < .2, "guest returns to the outdoor driveway after walking out")

func car_entry() -> void:
	var a := sim.actor("a")
	var garage := sim.shared[&"garage.world"] as GarageModule
	a.bag().add("key")
	var key := garage.car_right_cell().split(":")
	check(aim(a, "garage1", int(key[0]), int(key[1])), "car: real target vehicle")
	for id: String in ["b", "c"]: sim.travel(sim.actor(id), a.location(), a.pose)
	garage.roam.merge({"on": true, "stage": "wait", "waitT": 20.0, "x": -1e6, "y": -1e6}, true)
	command(a, "interact")
	check(a.choice.get("source") == "garage", "car: door opens real choice")
	command(a, "choice", {"index": 0})
	for i in 110:
		sim.tick(1.0 / 60.0)
		await physics_frame
	check(garage.driving() and a.vehicle and sim.gameplay.passengers == ["a"], "car: actual key task starts the driver alone")
	var b := sim.actor("b")
	command(b, "interact")
	check(b.vehicle and not sim.actor("c").vehicle, "car: nearby passenger boards using a normal interaction")
	for i in 6000:
		if garage.chase == null: break
		var d: Dictionary = garage.chase
		var axis: Vector2 = preload("res://tests/support/chase_driver.gd").axis(d)
		sim.input(a.id, {"epoch": sim.room.epoch, "scene": a.scene_version, "seq": i, "x": axis.x, "y": axis.y, "yaw": 0, "pitch": 0, "run": false})
		sim.tick(1.0 / 60.0)
	check(a.fate().ended == "car" and b.fate().ended == "car", "car: driving through all generated forks settles the occupants")
	check(sim.room.phase == "playing" and not sim.actor("c").fate().over(), "car: a teammate outside the car keeps playing")

func whitelist_entry() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	a.bag().add("usb")
	check(tile(a, "lab3", "D"), "whitelist: real management terminal reachable")
	command(a, "interact")
	var route := sim.shared[&"story.routes"] as RoutesModule
	check(route.hacked, "whitelist: real terminal writes whitelist")
	check(tile(b, "admin3", "D"), "whitelist: real data terminal reachable")
	command(b, "interact")
	var form := b.feature(&"school.admin_form") as AdminForm
	for index in AdminForm.QUESTIONS:
		check(not route.data_synced and b.choice.get("source") == "admin_form" and form.current_index() == index,
			"admin verification remains personal and blocks shared sync until submission")
		if form.current_index() != index: return
		check(command(b, "choice", {"index": form.option_order(index).find(0)}).get("ok", false),
			"the host accepts the current admin verification answer")
	check(b.choice.get("source")=="access_code","the authority requires a code")
	command(b,"choice",{"index":0,"digits":"0"})
	check(b.choice.get("source")=="access_code","bad code keeps the prompt open")
	command(b,"choice",{"index":0,"digits":(a.feature(&"story.routes") as RoutesModule).access.code})
	check(route.data_synced, "whitelist: teammate completes synchronization")
	var west := CampusLandmarks.point(CampusData.layout("out"), CampusData.campus(), "westgate") / CampusGeometry.U2M
	check(route.gate_at(west) == "w", "whitelist: the walkable map approach reaches the west reader")
	gather("out", west)
	command(a, "interact")
	for i in 3:
		if a.choice.is_empty(): break
		var q: Dictionary = RoutesModule.QUESTIONS[route.face_quiz["order"][int(route.face_quiz["done"])]]
		command(a, "choice", {"index": int(q["answer"])})
	command(a, "choice", {"index": 0})
	check(a.fate().ended == "face" and b.fate().ended.is_empty(), "whitelist: physical gate quiz and personal decision finish the route")

func portal_entry() -> void:
	var a := sim.actor("a")
	equip_route_backpack(a)
	check(tile(a, "lab1", "K"), "portal: actual bench reachable")
	command(a, "interact")
	command(a, "choice", {"index": 0})
	check(a.location() == "portal_tunnel", "portal: actual bench enters tunnel")
	check(tile(a, "portal_tunnel", "u"), "portal: diary is physically reachable")
	command(a, "interact")
	var facility := sim.shared[&"campus.facilities"] as FacilitiesModule
	check(facility.portal["diary"], "portal: reading diary reveals blueprints")
	for row: Array in [["lab2", [1]], ["lab4", [2]], ["lab5", [1, 2, 0]]]:
		for answer: int in row[1]:
			check(tile(a, row[0], "K"), "portal: real blueprint bench " + row[0])
			command(a, "interact")
			command(a, "choice", {"index": answer})
	check(facility.portal["sketch"], "portal: physical benches complete all three blueprints")
	for item: String in FacilitiesModule.PORTAL_PARTS:
		check(a.bag().add(item), "portal: equipped backpack holds " + item)
	tile(a, "lab1", "K")
	for id: String in ["b", "c"]: sim.travel(sim.actor(id), a.location(), a.pose)
	command(a, "interact")
	command(a, "choice", {"index": 0})
	check(facility.portal["open"], "portal: actual assembly consumes materials")
	# Return to the same built device via E, rather than invoking portal_ask directly.
	command(a, "interact")
	command(a, "choice", {"index": 0})
	check(a.fate().ended == "portal" and sim.actor("b").fate().ended.is_empty(), "portal: actual device lets the user escape without moving teammates")

func cyber_entry() -> void:
	var a := sim.actor("a")
	a.bag().add("phone")
	sim.inventory.reconcile(a)
	check(tile(a, "lab3", "n"), "cyber: real lab computer reachable")
	sim.gameplay.prepare(a)
	var phone := a.feature(&"phone.network") as PhoneModule
	phone.acquire()
	phone.device["network"] = true
	phone.device["wireless"] = {"status": "complete", "target": 240.0, "elapsed": 240.0}
	phone.device["download"] = {"status": "complete", "target": 60.0, "elapsed": 60.0}
	command(a, "interact")
	check(a.choice.get("menu") == "computer", "cyber: actual computer opens menu")
	command(a, "choice", {"index": 2})
	check(a.terminal and phone.terminal_open, "cyber: menu opens real server terminal")
	var helper := preload("res://tests/support/test_suite.gd").new(self)
	for line: String in helper._solve_lines(phone.puzzle): check(command(a, "terminal", {"line": line}).get("ok", false), "cyber: actual terminal command")
	check(phone.termination["status"] == "accepted", "cyber: submitted shutdown accepted")
	command(a, "cancel")
	# Long countdown uses the same authoritative shared scheduler as the running simulation.
	for i in 1200: sim.gameplay.shared_tick(.5)
	check(sim.gameplay.cyber_unlocked and not a.fate().over(), "cyber: elapsed countdown unlocks the north gate without a popup")
	var north := CampusLandmarks.point(CampusData.layout("out"), CampusData.campus(), "northgate") / CampusGeometry.U2M
	point(a, "out", north)
	command(a, "interact")
	check(a.fate().ended == "cyber" and sim.room.phase == "playing", "cyber: the north gate settles the person who uses it")

func dismissal_entry() -> void:
	var a := sim.actor("a")
	equip_route_backpack(a)
	var radio := sim.shared[&"story.broadcast"] as BroadcastModule
	for id: String in ["notice1", "notice2", "notice3", "notice4"]:
		check(a.bag().add(id), "dismissal: equipped backpack holds " + id)
	radio.b["book"] = true # Precollected pages/fuse; actual station interaction and reading remain mandatory.
	radio.b["fuse"] = true
	for person: CooperativeActor in sim.active_actors():
		person.school().day = 2
		person.school().tsec = 1100
	var room: Dictionary = CampusData.rooms()[BroadcastModule.ROOM]
	point(a, BroadcastModule.ROOM, CampusGeometry.tile_center(room, BroadcastModule.STATION[0], BroadcastModule.STATION[1]) + Vector2(0, 9))
	command(a, "interact")
	check(a.choice.get("source") == "broadcast", "dismissal: real broadcast station menu")
	command(a, "choice", {"index": 3})
	for page in 4:
		command(a, "mic", {"paper": "notice%d" % (page + 1), "held": true})
		for i in 32: sim.gameplay.shared_tick(.5)
	check(radio.b["phase"] == "bell", "dismissal: actual mic reads all four pages")
	for i in 65:
		var crowd := radio.crowd()
		if not crowd.is_empty(): gather("out", Vector2(float(crowd["x"]), float(crowd["y"])))
		sim.gameplay.shared_tick(1)
		if sim.room.phase == "ended": break
	check(sim.room.phase == "ended" and sim.room.alive_ids().is_empty() and sim.room.ending == "dismissal", "dismissal: the actual crowd can lead each follower out")
	check(a.point(CampusData.rooms()).distance_to(CampusGeometry.gate_center(CampusData.campus(), "n")) <= 45.0, "dismissal: followers settle within the north gate's actual exit radius")

func international_entry() -> void:
	var a := sim.actor("a")
	var visit := sim.shared[&"story.exchange"] as ExchangeModule
	visit.s["hit"] = 1 # Controlled rare visitor spawn; no bypass of its dialogue/escort.
	for person: CooperativeActor in sim.active_actors():
		person.school().day = 2
		person.school().tsec = 600
	gather("out", visit.reception_point())
	sim.gameplay.shared_tick(.1)
	var lead: Vector2 = visit.members()[0]
	point(a, "out", lead)
	for lang: String in ["de", "fr"]:
		command(a, "interact")
		var labels: Array = a.choice.get("labels", [])
		var pick := -1
		for i in labels.size():
			if String(labels[i]).contains(ExchangeModule.EXAM[lang]["n"]): pick = i
		check(pick >= 0, "international: real visitor offers " + lang)
		command(a, "choice", {"index": pick})
		for i in ExchangeModule.QUESTIONS: command(a, "choice", {"index": int(visit._order(lang)[i])})
	check(visit.s["phase"] == "qualified", "international: both real exams passed")
	command(a, "interact")
	var tail: Vector2 = visit.members().back()
	gather("out", tail + Vector2(4, 0))
	var south := CampusLandmarks.point(CampusData.layout("out"), CampusData.campus(), "southgate") / CampusGeometry.U2M
	point(sim.actor("b"), "out", south)
	sim.gameplay.shared_tick(ExchangeModule.GRACE + .1)
	check(sim.gameplay._escort_lost.get("b", false), "international: distant member is marked as lagging")
	tail = visit.members().back()
	point(sim.actor("b"), "out", tail + Vector2(4, 0))
	sim.gameplay.shared_tick(.1)
	check(not sim.gameplay._escort_lost.get("b", false), "international: catching up clears lagging and restores qualification")
	for i in 2000:
		tail = visit.members().back()
		gather("out", tail + Vector2(4, 0))
		sim.gameplay.shared_tick(.25)
		if sim.room.phase == "ended": break
	check(sim.room.phase == "ended" and sim.room.ending == "international", "international: each follower finishes the route at the escort destination")
	check(visit.at(visit.route_length()).p.distance_to(CampusGeometry.gate_center(CampusData.campus(), "n")) * CampusGeometry.U2M < 2.0, "international: the escort finishes beside the relocated north gate")


func internal_entry() -> void:
	var a := sim.actor("a")
	var b := sim.actor("b")
	var campus := sim.campus()
	var room := CampusData.layout("admin2")
	point(a,"admin2",CampusGeometry.tile_center(room,21,17))
	for i in 3: command(a,"interact")
	check(campus.office.total==2,"C01")
	for day in range(2,20):
		a.school().day=day
		command(a,"interact")
		if campus.office.open: break
	check(campus.office.open,"C02")
	point(b,"admin2",CampusGeometry.tile_center(room,20,2))
	command(b,"interact")
	check(campus.office.note,"C03")
	check(tile(b,"lab3","n"),"C04")
	command(b,"interact")
	command(b,"choice",{"index":5})
	check(b.choice.get("menu")=="office","C04")
	if b.choice.is_empty(): return
	command(b,"choice",{"index":int(campus.office.slot)})
	var net := b.feature(&"phone.network") as PhoneModule
	check(net.termination.status=="accepted","C04")
	for n in 100: sim.gameplay.shared_tick(.5)
	var data := saved("C05")
	sim.restore(data)
	check(net.termination.remaining==550,"C05")
	for n in 1100: sim.gameplay.shared_tick(.5)
	check(a.fate().ended=="cyber" and b.fate().ended=="cyber","C05")
