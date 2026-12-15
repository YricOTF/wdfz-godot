class_name CooperativeSimulation
extends Node
## Host authority. No UI or device input; one simulation tick for the shared campus.
signal checkpoint_requested
const EXAM_WAKE_GRACE := 30.0
var room: CooperativeRoom
var actors: Dictionary = {}
var shared: Dictionary = {}
var calendar := SchoolCalendar.new()
var inventory := CooperativeItems.new()
var patrol := CooperativePatrol.new()
# Frustum-edge directions only; clients cannot supply eyes, LOS results or visibility flags.
var _patrol_angles: Dictionary = {}
var physics := CooperativePhysics.new()
var gameplay: CooperativeGameplay
var leases: Dictionary = {}
var lease_info: Dictionary = {}
var _lease_generation := 0
var _departed: Dictionary = {}
var _seconds := 0.0
var _last_save := 0.0
var timings: Dictionary = {}
var spectators: Dictionary = {}


func setup(state: CooperativeRoom, seed_value: int, new_game: bool = true) -> void:
	room = state
	physics.name = "Physics"
	add_child(physics)
	room.assign_characters()
	var gift_rng := RandomNumberGenerator.new()
	gift_rng.seed = seed_value
	var slot := 0
	for id: String in room.members:
		var a := CooperativeFactory.actor(id, slot, room.difficulty, String(room.members[id]["talent"]), seed_value, shared, new_game)
		if new_game:
			inventory.ground.append(a.bag().seat_pack(a.location(), a.pose, a.own_seat))
			inventory.identify_pack(inventory.ground.back())
			var kid := a.feature(&"story.wuda_kid") as WudaKidModule
			kid.start(room.members[id].get("wuda_armed", false), gift_rng.randf(), false, a.bag())
		a.session.character_id = String(room.members[id]["character"])
		actors[id] = a
		a.school().sanity_lost.connect(_report_sanity.bind(id))
		a.event("notice", {"text": OpeningStory.handover(a.session.character_id)})
		room.members[id]["seat"] = a.own_seat
		inventory.reconcile(a)
		physics.place(a)
		slot += 1
	patrol.main = CampusData.make_patrol()
	# Authority navigation must never share mutable door callbacks with the host's replica.
	patrol.main.nav = CampusData.make_patrol_nav()
	for a: CooperativeActor in actors.values(): a.watcher().nav = patrol.main.nav
	(shared[&"story.exchange"] as ExchangeModule)._nav = patrol.main.nav
	(shared[&"story.broadcast"] as BroadcastModule)._nav = patrol.main.nav
	patrol.main.reset()
	patrol.main.nav.door_open = func(scene: String, c: int, r: int) -> bool: return campus().is_open("%s:%d:%d" % [scene, c, r])
	patrol.synchronize(actors)
	gameplay = CooperativeGameplay.new(self)
	gameplay.setup(seed_value)
	inventory.containers["rng_seed"] = str(seed_value)
	inventory.containers["rng_state"] = str((actors.values()[0] as CooperativeActor).bag()._rng.state)
	if new_game: inventory.stock_room(actor(room.host_id))


func campus() -> CampusModule:
	return shared[&"campus.world"] as CampusModule


func actor(id: String) -> CooperativeActor:
	return actors.get(id)


func _report_sanity(id: String) -> void:
	var a := actor(id)
	if not is_participating(id) or not room.members[id]["connected"] or a.fate().over(): return
	var feet := a.point(CampusData.rooms())
	patrol.sense(a, a.watcher().sanity_report(a.location(), feet, a.school().active_seconds))


func is_participating(id: String) -> bool:
	return actors.has(id) and room.members.has(id) and room.members[id]["state"] != "departed"


func active_actors() -> Array:
	return actors.values().filter(func(a: CooperativeActor) -> bool: return is_participating(a.id))


func normalize_members() -> void:
	if room == null or room.phase != "playing": return
	for a: CooperativeActor in active_actors():
		if a.fate().ended in CooperativeRoom.ENDINGS: room.members[a.id]["state"] = "escaped"
		else: room.members[a.id]["state"] = "dead" if a.fate().dead and not a.fate().wake_pending else "alive"
	if room.alive_ids().is_empty(): room.phase = "ended"


func lease(key: String, id: String) -> bool:
	if leases.has(key) and leases[key] != id: return false
	if not leases.has(key):
		_lease_generation += 1
		lease_info[key] = {"resource_id": key, "owner_member_id": id, "generation": _lease_generation, "operation_id": "%s:%d" % [room.epoch, _lease_generation], "expires": calendar.seconds + 120.0}
	leases[key] = id
	lease_info[key]["expires"] = calendar.seconds + 120.0
	return true


func lease_owner(source: String) -> String:
	for key: String in leases:
		if key == source or key.begins_with(source + "|"): return String(leases[key])
	return ""


func release_source(source: String, id: String) -> void:
	for key: String in leases.keys():
		if leases[key] == id and (key == source or key.begins_with(source + "|")):
			leases.erase(key)
			lease_info.erase(key)


func release(id: String, stop_movement: bool = true) -> void:
	for key: String in leases.keys():
		if leases[key] == id:
			leases.erase(key)
			lease_info.erase(key)
	if actors.has(id):
		if actors[id].choice.get("source") == "day":
			(actors[id].feature(&"school.days") as DayModule).answer(-1, CooperativeContext.base(actors[id]))
		actors[id].choice.clear()
		actors[id].terminal = false
		actors[id].mic = false
		if stop_movement: actors[id].clear_input()


func disconnect_member(id: String) -> void:
	gameplay.disconnected(id)
	if room.phase == "playing" and not exam_pending():
		_finish_offline_exams(Time.get_unix_time_from_system())


func departed(id: String) -> void:
	if not actors.has(id) or _departed.has(id): return
	_departed[id] = true
	var a: CooperativeActor = actors[id]
	gameplay.disconnected(id)
	gameplay.departed(id)
	release(id)
	inventory.recover(a)
	physics.remove_actor(id)


func exam_pending() -> bool:
	for a: CooperativeActor in actors.values():
		if is_participating(a.id) and room.members[a.id]["connected"] and not a.fate().over() and a.entrance_exam().phase != "done": return true
	return false


func _grade_exam(a: CooperativeActor, now: float) -> void:
	var exam := a.entrance_exam()
	if exam.phase == "waiting": exam.start(now, RandomNumberGenerator.new())
	if not exam.submit(): return
	exam.deadline = now + EXAM_WAKE_GRACE
	if a.talent().all_active():
		inventory.restore_phone(a)
		inventory.reconcile(a)
	checkpoint_requested.emit()


func _finish_offline_exams(now: float) -> void:
	for a: CooperativeActor in actors.values():
		var exam := a.entrance_exam()
		if exam.phase == "done" or not is_participating(a.id) or room.members[a.id]["connected"]: continue
		_grade_exam(a, now)
		exam.wake()
		checkpoint_requested.emit()


func _advance_exams(now: float) -> void:
	for a: CooperativeActor in active_actors():
		if a.fate().over(): continue
		var exam := a.entrance_exam()
		if exam.phase == "done": continue
		if exam.deadline == 0.0:
			exam.deadline = now + (EXAM_WAKE_GRACE if exam.phase == "graded" else exam.time_limit())
			checkpoint_requested.emit()
		if now < exam.deadline: continue
		if exam.phase == "graded":
			exam.wake()
			checkpoint_requested.emit()
		else:
			_grade_exam(a, now)


func _exam_command(a: CooperativeActor, data: Dictionary) -> Dictionary:
	var exam := a.entrance_exam()
	var now := Time.get_unix_time_from_system()
	if exam.phase in ["waiting", "writing"] and exam.deadline > 0.0 and now >= exam.deadline: _grade_exam(a, now)
	match String(data.get("action", "")):
		"exam_start":
			if exam.phase == "waiting":
				exam.start(now, RandomNumberGenerator.new())
				checkpoint_requested.emit()
		"exam_answer":
			if not SaveSchema.is_integer(data.get("index"), 0, EntranceExam.COUNT - 1) or not SaveSchema.is_integer(data.get("option"), 0, 3):
				return {"ok": false, "error": "无效的选项。"}
			if exam.answer(int(data.index), int(data.option), now): checkpoint_requested.emit()
		"exam_peek":
			return _exam_peek(a, data.get("index"), now)
		"exam_submit":
			if exam.phase == "writing": _grade_exam(a, now)
		"exam_wake":
			if exam.phase == "graded":
				exam.wake()
				checkpoint_requested.emit()
		_: return {"ok": false, "error": "等全队收好试卷后再行动。"}
	return {"ok": true}


func _exam_peek(a: CooperativeActor, index: Variant, now: float) -> Dictionary:
	if a.talent().id != "tech" or not a.bag().has("phone") or not SaveSchema.is_integer(index, 0, EntranceExam.COUNT - 1):
		return {"ok": false, "error": "当前无法偷看试题。"}
	var phone := a.feature(&"phone.network") as PhoneModule
	phone.set_context(CooperativeContext.base(a))
	match a.entrance_exam().peek(int(index), now, phone, a.fate().diff):
		EntranceExam.PeekResult.CAUGHT:
			gameplay.kill(a, EntranceExam.CAUGHT_LINE, EntranceExam.CAUGHT_SOURCE, EntranceExam.CAUGHT_SOURCE)
			checkpoint_requested.emit()
		EntranceExam.PeekResult.REVEALED:
			checkpoint_requested.emit()
		EntranceExam.PeekResult.ALREADY_SHOWN:
			pass
		EntranceExam.PeekResult.NO_POWER:
			return {"ok": false, "error": "手机电量不足。"}
		_:
			return {"ok": false, "error": "试卷已经收走。"}
	return {"ok": true}


func tick(dt: float) -> void:
	normalize_members()
	if room == null or room.phase != "playing" or room.paused_left > 0.0: return
	var exam_window := _seconds == 0.0
	if exam_pending():
		_advance_exams(Time.get_unix_time_from_system())
		if exam_pending():
			for a: CooperativeActor in active_actors():
				if a.fate().wake_pending and a.fate().death_source == EntranceExam.CAUGHT_SOURCE:
					gameplay.personal(a, dt)
			return
	if exam_window: _finish_offline_exams(Time.get_unix_time_from_system())
	_step(dt)


func _step(dt: float) -> void:
	var started := Time.get_ticks_usec()
	for key: String in lease_info.keys():
		if not lease_info.has(key): continue
		var holder := String(lease_info[key]["owner_member_id"])
		var source := key.get_slice("|", 0)
		var working: bool = (source == "garage" and gameplay.garage_jobs.has(holder)) or (source == "broadcast" and (gameplay._radio_job.get("owner") == holder or (actor(holder).mic and (shared[&"story.broadcast"] as BroadcastModule).held))) or (source == "exchange" and (shared[&"story.exchange"] as ExchangeModule).s["phase"] == "escort")
		if working and is_participating(holder) and room.members[holder]["connected"]: lease_info[key]["expires"] = calendar.seconds + 120.0
		if float(lease_info[key]["expires"]) <= calendar.seconds:
			var owner := actor(String(lease_info[key]["owner_member_id"]))
			if owner != null:
				gameplay.cancel_actor_jobs(owner)
				owner.event("notice", {"text": "操作等待过久，已释放占用；可以重新使用。"})
	_seconds += dt
	room.tick += 1
	room.record_participation(dt)
	var minutes := calendar.advance(dt)
	var contexts := {}
	var active: Array = []
	for id: String in actors:
		var a: CooperativeActor = actors[id]
		if room.members[id]["state"] in ["departed", "escaped"]: continue
		a.input_age += dt
		a.enter_cool = maxf(0.0, a.enter_cool - dt)
		if a.input_age > 0.25 or not room.members[id]["connected"]: a.clear_input()
		a.consume_input(id != room.host_id)
		a.school().advance_game_time(minutes)
		a.bag().drain_torch(minutes)
		a.session.clock.advance(dt)
		if a.school().seated and (absf(float(a.input["x"])) + absf(float(a.input["y"]))) > 0.08 and a.choice.is_empty():
			var stood := a.school().stand_up()
			if stood.has("pose"): a.pose = stood["pose"]
		physics.advance(a, dt)
		active.append(CooperativePhysics.instance_key(a))
		gameplay.personal(a, dt, minutes)
		if not a.vehicle and not CooperativePhysics.private_world(a.location()): contexts[id] = CooperativeContext.patrol(a)
	var personal_end := Time.get_ticks_usec()
	var nightmare := _patrol_observers(contexts, dt) if room.difficulty == "hard" else {}
	for e: Dictionary in patrol.step(dt, actors, contexts, room.members, nightmare):
		if e["kind"] == "patrol_cue":
			_relay_patrol_cue(e)
		elif actors.has(e["member"]):
			gameplay.apply_event(actors[e["member"]], "patrol", e)
	var patrol_end := Time.get_ticks_usec()
	gameplay.shared_tick(dt)
	var shared_end := Time.get_ticks_usec()
	for a: CooperativeActor in actors.values():
		inventory.reconcile(a)
		if room.members[a.id]["state"] == "departed": continue
		if not a.fate().over():
			for death: Dictionary in a.school().take_deaths(): gameplay.kill(a, String(death["msg"]), String(death["fx"]), String(death["source"]))
		if not a.fate().over() and not a.vehicle and a.choice.is_empty():
			var crossed := campus().crossing(a.location(), a.pose)
			if not crossed.is_empty(): travel(a, String(crossed["world"]), crossed["pose"], crossed.get("seamless", true))
		for text: String in a.bag().take_notices(): a.event("notice", {"text": text})
		for text: String in a.school().take_notices(): a.event("notice", {"text": text})
	active.append(String(patrol.main.pat["room"]))
	physics.sync_doors(campus(), gameplay.lifts, gameplay.lift_engines)
	physics.maintain(dt, active)
	timings = {"personal_us": personal_end - started, "patrol_us": patrol_end - personal_end, "shared_us": shared_end - patrol_end, "finish_us": Time.get_ticks_usec() - shared_end}
	if _seconds - _last_save >= 30.0:
		_last_save = _seconds
		checkpoint_requested.emit()


func _patrol_observers(contexts: Dictionary, dt: float = 0.0) -> Dictionary:
	var eyes: Array = []
	var living: Array = []
	var paused := false
	var drive: Variant = null
	if actors.has(gameplay.driver): drive = (actor(gameplay.driver).feature(&"garage.world") as GarageModule).chase
	for id: String in actors:
		var a := actor(id)
		if not room.members[id]["connected"] or room.members[id]["state"] != "alive" or a.fate().over(): continue
		if NightmarePatrol.special(a.location()) or a.input_age > 0.25: paused = true
		var c: Dictionary = contexts.get(id, {})
		if not c.is_empty():
			if patrol.protecting_approach(a, c, dt): paused = true
			living.append(PatrolNav.point(a.location(), c["x"], c["y"], c["fy"]))
			paused = paused or (c["seated"] and c["at_seat"]) or c["on_leave"] or (c["night"] and String(CampusData.rooms().get(a.location(), {}).get("host", "")).begins_with("dorm"))
		paused = paused or not a.choice.is_empty() or (a.feature(&"story.knife") as KnifeModule).captured() \
			or (a.feature(&"story.paper_plane") as PaperPlaneModule).phase() in ["read", "flight"] or (a.feature(&"body.injury") as BodyModule).fall != null
		var angles: Vector2 = _patrol_angles.get(id, Vector2(PI * 0.4999, deg_to_rad(42.0)))
		var sources := physics.patrol_eyes(a, angles, patrol.main.nightmare.horizontal_margin, drive)
		if sources.is_empty(): paused = true
		eyes.append_array(sources)
	return {"diff": "hard", "unobserved": physics.patrol_hidden.bind(eyes), "safe_landing": physics.patrol_hidden.bind(eyes, true), "nightmare_paused": paused or living.is_empty(),
		"living_points": living, "run_seed": int(inventory.containers.get("rng_seed", "0"))}


func _relay_patrol_cue(e: Dictionary) -> void:
	var p: Dictionary = e["point"]
	if not physics.space.contains(p["scene"]): return
	var source := PatrolObservation.point_in_space(p, physics.space.frame(p["scene"])) + Vector3.UP
	var cue := String(e["cue"])
	var recipient := String(e.get("recipient", ""))
	for id: String in actors:
		if not recipient.is_empty() and id != recipient: continue
		var a := actor(id)
		if not room.members[id]["connected"] or room.members[id]["state"] != "alive" or not physics.space.contains(a.location()) or a.vehicle: continue
		var body := physics.bodies[id] as CharacterBody3D
		var delta := source - (body.global_position + Vector3.UP * CampusGeometry.STANDING_EYE)
		var radius := 80.0 if cue == "teleport" or not recipient.is_empty() else 30.0
		if delta.length() > radius and recipient.is_empty(): continue
		var right := body.global_basis * Basis(Vector3.UP, float(a.pose["yaw"])).x
		a.event("patrol_cue", {"cue": cue, "pan": snappedf(right.dot(delta.normalized()), 0.1),
			"gain": maxf(0.25 if not recipient.is_empty() else 0.15, 1.0 - delta.length() / radius)})


func spawn(world: String) -> Dictionary:
	return campus().default_spawn(world)


func travel(a: CooperativeActor, world: String, pose: Dictionary, continuous: bool = false) -> void:
	if not campus().knows(world) or not pose.get("position") is Array or pose["position"].size() != 3 or not pose.has("yaw") or not pose.has("pitch"): return
	if world == "portal_tunnel" and a.location() != world:
		a.tunnel_return = {"world": a.location(), "pose": a.pose.duplicate(true)}
	elif a.location() == "portal_tunnel" and world == "lab1" and not a.tunnel_return.is_empty():
		world = String(a.tunnel_return["world"])
		pose = a.tunnel_return["pose"].duplicate(true)
		a.tunnel_return.clear()
	if a.id == patrol.target and CooperativePhysics.private_world(world):
		patrol.release_target()
	if a.id == patrol.target:
		patrol.main.set_context(CooperativeContext.patrol(a))
		patrol.main.left_scene(a.location(), world)
	var same_school := continuous and physics.space != null and physics.space.contains(a.location()) and physics.space.contains(world)
	gameplay.cancel_actor_jobs(a, not same_school)
	a.school().seated = false
	a.school().seat_id = ""
	if same_school:
		pose = physics.space.local_pose(world, physics.space.global_pose(a.location(), a.pose))
	a.travel(world, pose, same_school)
	physics.place(a,same_school)
	inventory.stock_room(a)


func command(id: String, data: Dictionary) -> Dictionary:
	if not is_participating(id) or data.get("epoch") != room.epoch: return {"ok": false, "error": "会话已失效。"}
	var a: CooperativeActor = actors[id]
	var sequence := int(data.get("seq", -1))
	var cached: Variant = room.cached(id, sequence)
	if cached is Dictionary: return cached
	if sequence <= a.command_sequence or sequence < 0: return {"ok": false, "error": "操作已过期。"}
	a.command_sequence = sequence
	var result := {"ok": false, "error": "当前无法操作。"}
	if data.get("action") == "spectate" and data.get("target") is String and a.fate().over() and not a.fate().wake_pending:
		var who := String(data.get("target", ""))
		if who in room.alive_ids():
			spectators[id] = who
			result = {"ok": true}
	if room.phase == "playing" and not a.fate().over() and room.members[id]["connected"] and room.paused_left <= 0.0:
		if exam_pending():
			result = _exam_command(a, data)
		elif data.get("action") in ["exam_start", "exam_submit", "exam_wake"] \
				and a.entrance_exam().phase == "done" and a.entrance_exam().score >= 0:
			# A delayed repeat may outlive the final student's wake-up snapshot.
			# No score, time, answers or phone state may be changed after grading.
			result = {"ok": true}
		else:
			result = gameplay.command(a, data)
	if result.get("ok", false) and data.get("action") in ["interact", "item", "pickup", "drop", "give", "camera_flash", "lift_close"]:
		a.gesture_until = room.tick + roundi(.5 * Engine.physics_ticks_per_second)
	room.remember(id, sequence, result)
	inventory.reconcile(a)
	return result


func input(id: String, data: Dictionary) -> void:
	if not is_participating(id) or actor(id).fate().over() or room.phase != "playing" or room.paused_left > 0 or data.get("epoch") != room.epoch or not room.members[id]["connected"]: return
	if exam_pending(): return
	var view: Variant = data.get("view")
	if view is Array and view.size() == 2 and SaveSchema.number_in(view[0], 0.005, PI * 0.5) and SaveSchema.number_in(view[1], 0.005, PI * 0.5):
		_patrol_angles[id] = Vector2(view[0], view[1])
	if data.has("frames"):
		var surface: Variant = data.get("surface", AtmosDirector.WORLD)
		if not SaveSchema.is_integer(surface, AtmosDirector.WORLD, AtmosDirector.BLOCKED): surface = AtmosDirector.BLOCKED
		actors[id].queue_inputs(LanProtocol.inputs(data), data.get("phone") == true and actor(id).bag().has("phone"), int(surface))
	elif LanProtocol.input_valid(data):
		actors[id].accept_input(data)


func reachable(a: CooperativeActor, entry: Dictionary) -> bool:
	var entries := CooperativeGround.local_entries([entry], a.location(), physics.space)
	if entries.is_empty(): return false
	var e: Dictionary = entries[0]
	var local := Vector3(e["x"], e["y"], e["z"])
	var p: Array = a.pose["position"]
	if Vector2(local.x - p[0], local.z - p[2]).length() > InventoryModule.PICK_REACH or absf(local.y - p[1]) > InventoryModule.PICK_RISE: return false
	var region: CampusWorld = physics.geometry[CooperativePhysics.instance_key(a)]
	var eye := Vector3(p[0], p[1], p[2]) + Vector3.UP * (CameraMotion.SEATED_EYE if a.school().seated else CameraMotion.EYE)
	return region.ground_visible(eye, local)


func motion(for_id: String) -> Dictionary:
	var data := {"epoch": room.epoch, "tick": room.tick, "players": {}}
	if not actors.has(for_id): return data
	var viewer: CooperativeActor = actors[for_id]
	var observing := observed(for_id)
	if observing != "": viewer = actor(observing)
	for id: String in actors:
		var a: CooperativeActor = actors[id]
		if room.members[id]["state"] in ["departed", "escaped"]: continue
		if a.vehicle and not viewer.vehicle: continue
		var common := physics.space != null and physics.space.contains(a.location()) and physics.space.contains(viewer.location())
		if id != viewer.id and (CooperativePhysics.private_world(a.location()) or CooperativePhysics.private_world(viewer.location())): continue
		if id != for_id and a.location() != viewer.location() and not common: continue
		if id != viewer.id and bool(a.watcher().hide["on"]): continue
		var school_pose := common and id != viewer.id
		var pose := physics.space.global_pose(a.location(), a.pose) if school_pose else a.pose
		data["players"][id] = {"pose": _motion_pose(pose), "school": school_pose, "world": a.location(), "scene": a.scene_version, "ack": a.processed_sequence, "moving": a.moving, "running": a.running, "seated": a.school().seated, "hiding": bool(a.watcher().hide["on"]), "dead": a.fate().dead}
		var state: Dictionary = data["players"][id]
		if a.school().seated:
			var seat := a.school().seated_anchor()
			if not seat.is_empty():
				state["seat_yaw"] = physics.space.global_pose(a.location(), seat).yaw if school_pose else seat.yaw
		if a.seamless_from >= 0: state["seam"] = true
		var body := a.feature(&"body.injury") as BodyModule
		if id == viewer.id:
			var snack := a.bag().snack_active()
			state["sprint"] = a.school().can_run(snack) and body.can_run()
			state["speed"] = roundi(1000.0 * a.bag().weight_speed() * (1.5 if snack else 1.0) * body.speed_mul())
		var act := ""
		if a.vehicle: act = "drive" if gameplay.driver == id else "ride"
		elif body.fall != null: act = "fall" if body.fall["kind"] == "roof" else "vault"
		elif body.treat != null: act = "bandage"
		elif a.terminal or a.activities.game == "snake": act = "type"
		elif a.mic: act = "speak"
		elif (a.feature(&"story.knife") as KnifeModule).captured(): act = "crouch"
		elif (a.feature(&"story.paper_plane") as PaperPlaneModule).phase() in ["read","flight"]: act = "read"
		elif a.gesture_until > room.tick: act = "interact"
		elif a.moving and not body.can_run(): act = "limp"
		var gear := int(a.bag().torch_on) + 2 * int(a.bag().brolly_up)
		if (a.held_phone or a.activities.game == "plane") and gear != 3:
			gear |= 4
			if act.is_empty() and not a.moving and not a.school().seated: act = "read"
		if not act.is_empty(): state["act"] = act
		if gear != 0: state["gear"] = gear
	var watcher := patrol.main
	var where := watcher.position()
	var source := String(where["scene"])
	if watcher.pat["state"] == "walk" and watcher.pat["transition"] == null and (source == viewer.location() or (physics.space.contains(source) and physics.space.contains(viewer.location()))):
		var toward := watcher.look_point()
		# Keep the figure on the motion stream, independent of reliable snapshots.
		data["patrol"] = [source, roundi(where["x"] * 100), roundi(where["y"] * 100), roundi(where["fy"] * 1000),
			roundi(toward["x"] * 100), roundi(toward["y"] * 100), watcher.pat["behavior"]]
	return data


## Millimetre / 0.0001 rad presentation samples keep four-player motion below
## ENet's MTU. Authoritative state and saves retain their full precision.
static func _motion_pose(pose: Dictionary) -> Dictionary:
	var p: Array = pose["position"]
	return {"position":[snappedf(p[0],.001),snappedf(p[1],.001),snappedf(p[2],.001)],
		"yaw":snappedf(pose["yaw"],.0001),"pitch":snappedf(pose["pitch"],.0001)}


func state_for(id: String) -> Dictionary:
	if not actors.has(id): return {}
	var a: CooperativeActor = actors[id]
	var data := a.capture()
	data["room"] = room.public_state()
	data["item_revision"] = inventory.revision
	data["items"] = {}
	data["item_units"] = {}
	for item: String in inventory.owners.get(id, {}):
		data["items"][item] = inventory.current_uid(id, item)
		var held: Variant = inventory.owners[id][item]
		data["item_units"][item] = held.duplicate() if held is Array else [held]
	data["patrol_target"] = patrol.target if room.debug_run else ""
	data["cyber_unlocked"] = gameplay.cyber_unlocked
	data["driver"] = gameplay.driver
	data["car_job"] = gameplay.garage_jobs.get(id, {}).duplicate(true)
	data["search_progress"] = a.bag().search_progress()
	data["operation_id"] = gameplay.operation_id(a)
	data["team"] = team_for(a)
	if exam_pending():
		data["exam_pending"] = true
		var exam := a.entrance_exam()
		data["exam_left"] = clampf(exam.deadline - Time.get_unix_time_from_system(), 0, exam.time_limit()) if exam.deadline > 0.0 else -1.0
	elif (a.feature(&"school.course_exam") as CourseExam).phase == "writing":
		data["course_now"] = Time.get_unix_time_from_system()
	var radio: BroadcastModule = shared[&"story.broadcast"]
	data["radio_live"] = {"held": radio.held, "progress": radio.progress}
	var observing := observed(id)
	if observing != "":
		data["observed"] = actor(observing).capture()
		data["observed"]["id"] = observing
		data["observed"]["car_job"] = gameplay.garage_jobs.get(observing, {}).duplicate(true)
		data["observed"]["search_progress"] = actor(observing).bag().search_progress()
	return data


## Small, reliable team summaries stay out of the MTU-limited motion stream.
func team_for(viewer: CooperativeActor) -> Dictionary:
	var team := {}
	for id: String in actors:
		if room.members[id]["state"] == "departed": continue
		var other := actor(id)
		var distance := physics.actor_distance(viewer, other) if not viewer.vehicle and not other.vehicle else INF
		team[id] = {"seated": other.school().seated, "seat_id": other.school().seat_id,
			"place": other.school().place_name(other.location(), float(other.pose["position"][1]), other.point(CampusData.rooms())),
			"distance": snappedf(distance, .1) if is_finite(distance) else -1.0,
			"can_give": id != viewer.id and room.members[id]["connected"] and not viewer.fate().over() and not other.fate().over() and distance <= 2.0 and physics.can_exchange(viewer, other)}
	return team


func observed(id: String) -> String:
	if not actors.has(id) or not actor(id).fate().over() or actor(id).fate().wake_pending: return ""
	var alive := room.alive_ids()
	if alive.is_empty(): return ""
	var who := String(spectators.get(id, ""))
	if who not in alive: who = String(alive[0])
	spectators[id] = who
	return who


func capture() -> Dictionary:
	for a: CooperativeActor in actors.values(): inventory.reconcile(a)
	var people := {}
	for id: String in actors: people[id] = actors[id].capture(true)
	return {"format": "wdfz-godot-coop", "version": 1, "map_version": SaveSchema.MAP_VERSION, "room": room.public_state(), "calendar": calendar.capture(), "actors": people,
		"items": inventory.capture(), "patrol": patrol.capture(), "gameplay": gameplay.capture(), "leases": leases.duplicate(), "lease_info": lease_info.duplicate(true), "seconds": _seconds}


## Caller validates the entire candidate before setup/restore; keep the new room epoch.
func restore(data: Dictionary) -> void:
	data = CampusMapMigration.cooperative(data)
	calendar.restore(data["calendar"])
	for id: String in actors:
		var member := actor(id)
		member.restore(data["actors"][id])
		member.pose = physics.space.resume_pose(member.location(), member.pose)
		member.school().reconcile_seat(member.location(), member.pose)
		member.session.character_id = room.members[id]["character"]
		room.members[id]["seat"] = member.own_seat
		if is_participating(id) and member.fate().ended not in CooperativeRoom.ENDINGS: physics.place(member)
		else: physics.remove_actor(id)
	inventory.restore(data["items"], CampusData.rooms())
	for world: CampusWorld in physics.geometry.values():
		if world.loot_fixtures != null: world.loot_fixtures.apply(inventory.containers.open_loot_sites, false)
	CampusSpace.resume_ground_items(inventory.ground, physics.space.rooms,physics.space)
	CampusSpace.resume_ground_items(inventory.stash, physics.space.rooms,physics.space)
	for a: CooperativeActor in actors.values(): inventory.restore_phone(a)
	patrol.restore(data["patrol"])
	patrol.synchronize(actors)
	leases = data["leases"].duplicate()
	lease_info.clear()
	for key: String in leases.keys():
		var id := String(leases[key])
		leases.erase(key)
		if is_participating(id) and not actor(id).fate().over(): lease(key, id)
	gameplay.restore(data["gameplay"])
	for key: String in leases.keys():
		if not leases.has(key): continue
		var owner := actor(String(leases[key]))
		var source := key.get_slice("|", 0)
		var active: bool = owner.choice.get("source") == source or (source == "terminal" and owner.terminal) or (source == "broadcast" and (owner.mic or gameplay._radio_job.get("owner") == owner.id)) or (source == "garage" and gameplay.garage_jobs.has(owner.id)) or (source == "exchange" and (shared[&"story.exchange"] as ExchangeModule).s["phase"] == "escort")
		var expired := float(data.get("lease_info", {}).get(key, {}).get("expires", calendar.seconds + 1)) <= calendar.seconds
		if not active or expired: release_source(source, owner.id)
	physics.sync_doors(campus(),gameplay.lifts,gameplay.lift_engines)
	_seconds = float(data.get("seconds", 0))
	# Earlier checkpoints could advance while an offline player still had an unfinished paper.
	if _seconds > 0.0:
		for member: CooperativeActor in active_actors():
			if member.entrance_exam().phase == "done": continue
			_grade_exam(member, Time.get_unix_time_from_system())
			member.entrance_exam().wake()
	room.tick = int(data["room"]["tick"])
	room.debug_run = bool(data["room"].get("debug", false))
	for a: CooperativeActor in actors.values(): inventory.reconcile(a)
	for a: CooperativeActor in active_actors(): inventory.stock_room(a)


func _exit_tree() -> void:
	for a: CooperativeActor in actors.values():
		for feature: FeatureModule in a.session.modules._modules.values():
			if feature.has_method("set_context"): feature.call("set_context", {})
			for property: Dictionary in feature.get_property_list():
				if int(property["type"]) == TYPE_CALLABLE: feature.set(property["name"], Callable())
		a.watcher().nav.door_open = Callable()
	for feature: FeatureModule in shared.values():
		if feature.has_method("set_context"): feature.call("set_context", {})
	if patrol.main != null:
		patrol.main.nav.door_open = Callable()
		patrol.main.zone_active = Callable()
		patrol.main.elevator = null
		patrol.main.camouflage = Callable()
	if gameplay != null:
		gameplay.stories.game = null
		gameplay.stories.sim = null
		for engine: ElevatorModule in gameplay.lift_engines.values():
			engine.closed_hook = Callable()
			engine.unsafe_check = Callable()
		gameplay.lifts.closed_hook = Callable()
		gameplay.lifts.unsafe_check = Callable()
	actors.clear()
	shared.clear()
