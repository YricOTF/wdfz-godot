class_name CooperativeGameplay
extends RefCounted
## Commands and rule events share one authoritative application boundary.
const SOURCES := {"knife": &"story.knife", "inception": &"story.inception", "maze": &"campus.maze", "paper": &"story.paper_plane", "gaze": &"story.window_gaze", "tales": &"campus.tales", "rules": &"dlc.campus_rules", "facilities": &"campus.facilities", "routes": &"story.routes", "garage": &"garage.world", "phone": &"phone.network", "broadcast": &"story.broadcast", "exchange": &"story.exchange", "investigation": &"story.investigation", "day": &"school.days", "body": &"body.injury", "anomaly": &"anomaly.world", "marks": &"campus.marks"}
var stories: CooperativeStories
var sim: CooperativeSimulation
var lifts: ElevatorModule
var lift_engines: Dictionary = {}
var lift_owners: Dictionary = {}
var lift_riders: Dictionary = {}
var driver := ""
var passengers: Array = []
var anomaly_owner := ""
var anomaly_round := 0
var anomaly_participants: Array = []
var termination_owner := ""
var _radio_job: Dictionary = {}
var cyber_unlocked := false
var _escort_lag: Dictionary = {}
var _escort_lost: Dictionary = {}
var _offer_sequence := 0
var garage_jobs: Dictionary = {}


func _init(authority: CooperativeSimulation) -> void:
	sim = authority
	stories = CooperativeStories.new(sim, self)


func new_offer_id() -> String:
	_offer_sequence += 1
	return "%s:%d" % [sim.room.epoch, _offer_sequence]


func operation_id(a: CooperativeActor) -> String:
	for key: String in sim.lease_info:
		var lease: Dictionary = sim.lease_info[key]
		if lease["owner_member_id"] == a.id and ((a.terminal and key.begins_with("terminal|")) or (a.mic and key == "broadcast")):
			return String(lease["operation_id"])
	return ""


func lease(a: CooperativeActor, source: String, quiet: bool = false) -> bool:
	var key := source
	if source in ["facilities", "investigation", "marks", "routes", "garage", "terminal"]:
		var hit := sim.campus().interaction_hit(a.location(), a.pose)
		key += "|%s:%s:%s" % [a.location(), hit.get("c", "personal-" + a.id), hit.get("r", "")]
	if sim.lease(key, a.id): return true
	if not quiet: a.event("notice", {"text": "队友正在操作这里，请稍等或使用其他设施。"})
	return false


func release_finished(a: CooperativeActor, source: String) -> void:
	if a.choice.get("source") == source: return
	if source == "garage" and garage_jobs.has(a.id): return
	if source == "broadcast" and (a.mic or not _radio_job.is_empty() or (sim.shared[&"story.broadcast"] as BroadcastModule).held): return
	if source == "exchange" and (sim.shared[&"story.exchange"] as ExchangeModule).s["phase"] == "escort": return
	if source == "phone":
		if a.terminal: return
		sim.release_source("terminal", a.id)
	sim.release_source(source, a.id)


func setup(seed_value: int) -> void:
	lifts = ElevatorModule.new(CampusData.rooms())
	lifts.reset()
	lifts.set_seed(seed_value)
	lifts.closed_hook = sim.patrol.main.elevator_closed
	# Shared lifts remain available while an entrant explores a personal maze.
	lifts.unsafe_check = func() -> bool: return false
	for host: String in ElevatorModule.HOSTS:
		var engine := ElevatorModule.new(CampusData.rooms())
		engine.reset()
		engine.set_seed(seed_value)
		engine.unsafe_check = func() -> bool: return false
		engine.closed_hook = sim.patrol.main.elevator_closed
		lift_engines[host] = engine
		lift_riders[host] = []
		lifts.lifts[host] = engine.lifts[host]
	for a: CooperativeActor in sim.active_actors():
		a.watcher().elevator = lifts
		a.watcher().camouflage = func() -> bool:
			var radio: BroadcastModule = sim.shared[&"story.broadcast"]
			var previous := radio._c
			var at := a.point(CampusData.rooms())
			radio.set_context({"scene": a.location(), "x": at.x, "y": at.y})
			var covered := radio.cover()
			radio.set_context(previous)
			return covered
		a.watcher().zone_active = func(z: Dictionary) -> bool: return z.get("when") == "broadcast" and (sim.shared[&"story.broadcast"] as BroadcastModule).zone_live()
		var phone := a.feature(&"phone.network") as PhoneModule
		phone.set_seed(seed_value)
	stories.setup(seed_value)
	var exchange := sim.shared[&"story.exchange"] as ExchangeModule
	exchange.roll(seed_value)
	sim.patrol.main.elevator = lifts
	sim.patrol.main.zone_active = func(z: Dictionary) -> bool: return z.get("when") == "broadcast" and (sim.shared[&"story.broadcast"] as BroadcastModule).zone_live()


func prepare(a: CooperativeActor) -> Dictionary:
	var ctx := CooperativeContext.base(a)
	for source: String in SOURCES:
		var m := a.feature(SOURCES[source])
		if m.has_method("set_context"): m.call("set_context", CooperativeContext.investigation(a, ctx) if source == "investigation" else ctx)
	var body_ctx := ctx.duplicate()
	body_ctx["anomaly"] = bool(ctx["anomaly_active"])
	(a.feature(&"body.injury") as BodyModule).set_context(body_ctx)
	var marks_ctx := ctx.duplicate()
	marks_ctx.merge({"has_chalk": a.bag().has("chalk"), "floor": float(a.pose["position"][1]), "eye": 1.6, "solid": func(q: Vector2) -> bool: return not bool(ctx["can_stand"].call(q))}, true)
	(a.feature(&"campus.marks") as MarksModule).set_context(marks_ctx)
	sim.campus().seat_query = func(world: String, c: int, r: int) -> Dictionary:
		var key := "%s:%d:%d" % [world, c, r]
		for other: CooperativeActor in sim.actors.values():
			if other.own_seat != key: continue
			var occupied := sim.active_actors().any(func(p: CooperativeActor) -> bool: return p.school().seated and p.school().seat_id == key and p.id != a.id)
			return {"own": a.own_seat == key, "occupied": occupied}
		return {}
	sim.campus().has_item = a.bag().has
	sim.campus().car_hint = (a.feature(&"garage.world") as GarageModule).car_hint
	sim.campus().facility_hint = (a.feature(&"campus.facilities") as FacilitiesModule).hint
	sim.campus().rest_out = (a.feature(&"campus.facilities") as FacilitiesModule).rest_out
	(a.feature(&"story.routes") as RoutesModule).face_remedy = a.talent().face_remedy
	(a.feature(&"campus.facilities") as FacilitiesModule).rest_intercept = func(key: String) -> bool: return stories.rest(a, key)
	a.watcher().set_context(CooperativeContext.patrol(a, ctx))
	stories.prepare(a, ctx)
	return ctx


func _owner(source: String) -> CooperativeActor:
	var id := sim.lease_owner(source)
	if sim.is_participating(id) and not sim.actors[id].fate().over(): return sim.actors[id]
	for candidate: String in sim.room.alive_ids():
		if sim.actors.has(candidate): return sim.actors[candidate]
	return null


## The host owns quotas, cooldowns and the notebook. The unreliable input window
## describes which display the member actually has open; only that member hears it.
func _atmosphere(a: CooperativeActor, ctx: Dictionary, dt: float) -> void:
	var budget := a.feature(&"story.dread") as DreadModule
	var director_ctx := ctx.duplicate()
	var watching := a.watcher()
	director_ctx["an_active"] = ctx.anomaly_active
	director_ctx["chase"] = watching.chasing()
	director_ctx["inspect"] = a.school().inspection_active()
	director_ctx["surface"] = a.atmos_surface
	director_ctx["safe"] = a.school().in_dorm(a.location()) or a.school().at_my_seat(a.location(), ctx.w)
	director_ctx["blocked"] = (not sim.room.members[a.id].connected or a.fate().over() or ctx.anomaly_active
		or director_ctx.chase or director_ctx.inspect or a.vehicle or ctx.hiding or ctx.choice_open or a.terminal or a.mic
		or ctx.in_lift or a.location() in CampusSpace.SEPARATE or not a.activities.game.is_empty()
		or (a.feature(&"story.knife") as KnifeModule).captured()
		or (a.feature(&"story.paper_plane") as PaperPlaneModule).phase() in ["read", "flight"]
		or (a.feature(&"school.days") as DayModule).waiting != null or (a.feature(&"story.fake_normal") as FakeNormalModule).active())
	director_ctx["door_open"] = func(c: int, row: int) -> bool: return sim.campus().is_open("%s:%d:%d" % [a.location(), c, row])
	director_ctx["watcher_at"] = func() -> Variant: return AtmosDirector.watcher_position(watching, a.location(), sim.physics.space)
	budget.set_context(director_ctx)
	budget.advance_pressure(dt)
	var cue := budget.director.tick(dt, budget, director_ctx)
	if cue.is_empty(): return
	if cue.id == "F2":
		var notebook := a.feature(&"story.investigation") as InvestigationModule
		if not notebook.visible("hall:laughter"):
			notebook.set_context(CooperativeContext.investigation(a, ctx))
			notebook.record("hall:laughter", AtmosDirector.LAUGH_NOTE, "推测")
	a.event("atmosphere", cue)


func personal(a: CooperativeActor, dt: float) -> void:
	if a.fate().dead:
		a.death_elapsed += dt
		if a.fate().wake_pending and a.death_elapsed >= DeathCG.duration(DeathCG.resolve(a.fate().death_source,a.fate().death_fx),StoryModule.duration(a.fate().death_fx)):
			var exam_wake := a.fate().death_source == EntranceExam.CAUGHT_SOURCE
			var left := a.fate().finish_wake()
			a.school().dream_wake_reset()
			a.school().tsec = sim.calendar.tsec
			a.school().day = sim.calendar.day
			a.watcher().hide["on"] = false
			(a.feature(&"anomaly.world") as AnomalyModule).dream_wake()
			sim.travel(a, "teach1", a.school().start_seated("teach1"))
			a.school().start_seated("teach1")
			a.event("wake", {"left":left, "text": "预知梦 · 我回到了自己的座位，队友仍在继续行动。"})
			if exam_wake: sim.checkpoint_requested.emit()
		return
	if a.fate().ended != "": return
	if (a.feature(&"story.knife") as KnifeModule).captured():
		stories.tick_capture(a, dt)
		return
	if sim.room.members[a.id]["connected"]:
		var line := (a.feature(&"story.wuda_kid") as WudaKidModule).tick(dt)
		if not line.is_empty(): a.event("notice", {"text": line})
	var ctx := prepare(a)
	_atmosphere(a, ctx, dt)
	if a.vehicle: return
	var paper := a.school().seat_card
	if paper.clearance == 1:
		var route := a.feature(&"story.routes") as RoutesModule
		var back := route.step_paper_trial(paper, a.location(), ctx["w"])
		if not back.is_empty():
			sim.travel(a, "out", back)
			drain(a, "routes")
			ctx = prepare(a)
	var approaching := a.watcher().approach()
	var threat := bool(a.watcher().pat["locked"]) or a.watcher().local_threat() or (not approaching.is_empty() and float(approaching["distance"]) < 220.0)
	var locker_beat := a.locker.tick(dt, bool(a.watcher().hide["on"]), threat, a.wuda_kid().factor(0.10))
	if not locker_beat.is_empty():
		a.event("locker", {"beat": locker_beat})
		if locker_beat == "push":
			a.school().change_san(-LockerOverstay.SAN_COST, minf(a.school().san, 1.0))
			apply_result(a, a.watcher().hide_out())
	ctx["calendar"] = false
	ctx["snack"] = a.bag().snack_active()
	ctx["weight_recovery"] = a.bag().weight_recovery()
	ctx["pill_san"] = a.bag().step(dt)
	ctx["patrol_threat"] = a.watcher().local_threat() and sim.patrol.target == a.id
	a.school().step(dt, ctx)
	sim.inventory.prepare_search(a)
	var prior_ground_size := sim.inventory.ground.size()
	a.bag().search_tick(dt, a.location(), ctx["w"], _ground_site.bind(a, true))
	sim.inventory.finish_search(a, prior_ground_size)
	for e: Dictionary in a.school().take_events():
		if e["kind"] == "absence": sim.patrol.permanent[a.id] = String(e["id"])
		elif e["kind"] == "rollcall_sound": a.event("sound", {"cue": e["cue"], "options": {"k": .65}})
		elif e["kind"] == "empty_seat_answer": _classroom_witnesses(a, e["stamp"])
	var phone := a.feature(&"phone.network") as PhoneModule
	phone.tick(dt, false)
	a.terminal = phone.terminal_open
	if not a.activities.game.is_empty() and (ctx["busy"] or a.school().inspection_pending() or a.terminal or (a.activities.game == "plane" and not phone.available())):
		a.activities.close()
		a.event("notice", {"text": "我收起了游戏，先应付眼前的事。"})
	var game_gain := a.activities.tick(dt, float(a.school().pressure()["rest"]), a.wuda_kid().action_cooldown_mul())
	if game_gain > 0: a.school().change_san(game_gain, -INF, 100.0)
	drain(a, "phone")
	var day := a.feature(&"school.days") as DayModule
	day.tick_day(a.school().day, a.school().tsec)
	drain(a, "day")
	var body := a.feature(&"body.injury") as BodyModule
	var medkits := a.bag().count("medkit")
	var treating_unit := -1
	if body.treat != null:
		var uid: Variant = body.treat.get("uid")
		treating_unit = sim.inventory.unit_index(a.id, "medkit", uid) if uid is String else -1
		if treating_unit < 0 or treating_unit >= medkits:
			body.treat = null
			a.event("notice", {"text": "急救包已经不在身边，包扎已取消。"})
		else:
			body.treat["unit"] = treating_unit
	body.tick(dt)
	if a.bag().count("medkit") < medkits:
		sim.inventory.take_uid(sim.inventory.owners[a.id], "medkit", treating_unit)
	a.school().stam = clampf(a.school().stam, 0, maxf(0, a.school().stamina_max() - body.stamina_cap_drop()))
	drain(a, "body")
	var mates := a.feature(&"school.classmates") as ClassmatesModule
	mates.tick(a.location(), a.point(CampusData.rooms()), a.school().viol, false)
	for e: Dictionary in mates.take_events(): a.event("notice", e)
	if mates.state.get("blocking", false) and mates.state.get("door") is Dictionary:
		var door: Dictionary = mates.state["door"]
		sim.campus().force_close("%s:%d:%d" % [a.location(), int(door["c"]), int(door["r"])])
	if a.school().san > 1: a.school().change_san(-mates.pressure(a.location(), a.school().viol) * dt, 1.0)
	var exploration := a.feature(&"campus.exploration") as ExplorationModule
	if exploration != null:
		exploration.set_context({"scene": a.location(), "x": ctx["x"], "y": ctx["y"], "door_open": func(c: int, r: int) -> bool: return sim.campus().is_open("%s:%d:%d" % [a.location(), c, r])})
		exploration.tick(dt)
	(a.feature(&"campus.facilities") as FacilitiesModule).spot_tick()
	drain(a, "facilities")
	if not a.choice.is_empty() and a.choice.has("remaining"):
		a.choice["remaining"] = maxf(0.0, float(a.choice["remaining"]) - dt)
		if a.choice["remaining"] <= 0.0: choose(a, -1)
	for job: Dictionary in a.pending.duplicate():
		job["left"] = float(job["left"]) - dt
		if job["left"] <= 0.0:
			a.pending.erase(job)
			if job["kind"] == "portal_ask" and a.location() == job["world"]:
				(a.feature(&"campus.facilities") as FacilitiesModule).portal_ask()
				drain(a, "facilities")
	stories.tick(a, dt)
	if a.location() != MazeModule.ROOM and float(a.pose["position"][1]) < -8.0: kill(a, "你跌出了有支撑的地方。", "abyss", "campus_fall")


func shared_tick(dt: float) -> void:
	var a := _owner("routes")
	if a == null: return
	prepare(a)
	(a.feature(&"story.routes") as RoutesModule).tick(dt)
	drain(a, "routes")
	_lift_tick(dt)
	_garage_tick(dt)
	_broadcast_tick(dt)
	_exchange_tick(dt)
	_anomaly_tick(dt)
	var common_phone: PhoneModule
	if not termination_owner.is_empty() and sim.actors.has(termination_owner): common_phone = sim.actor(termination_owner).feature(&"phone.network") as PhoneModule
	if common_phone != null:
		# The server countdown belongs to the world, even if its first operator died.
		prepare(a)
		common_phone.set_context(CooperativeContext.base(a))
		common_phone.tick_termination(dt)
		for event: Dictionary in common_phone.take_events(): apply_event(a, "phone", event)
		for person: CooperativeActor in sim.active_actors():
			if person.id == termination_owner: continue
			var phone := person.feature(&"phone.network") as PhoneModule
			phone.run_seed = common_phone.run_seed
			phone.attempt_id = common_phone.attempt_id
			phone.puzzle = common_phone.puzzle.duplicate(true)
			phone.termination = common_phone.termination.duplicate(true)


func _ground_site(a: CooperativeActor, pack: bool) -> Dictionary:
	var world: CampusWorld = sim.physics.geometry.get(CooperativePhysics.instance_key(a))
	if world == null: return {}
	var anchor := a.school().seated_anchor(true) if a.school().reconcile_seat(a.location(), a.pose) else {}
	var occupied := CooperativeGround.local_entries(sim.inventory.ground, a.location(), sim.physics.space) if pack else []
	return world.drop_site(a.pose, anchor, pack, occupied)


func command(a: CooperativeActor, data: Dictionary) -> Dictionary:
	if not SaveSchema.is_integer(data.get("scene"), 1, 2147483647) or int(data["scene"]) != a.scene_version: return {"ok": false, "error": "场景已经变化，请重试。"}
	if not data.get("action") is String: return {"ok": false, "error": "操作格式无效。"}
	for key: String in ["item", "uid", "to", "operation", "line", "paper", "route"]:
		if data.has(key) and (not data[key] is String or String(data[key]).length() > 256): return {"ok": false, "error": "操作参数无效。"}
	for key: String in ["accept", "held", "stow"]:
		if data.has(key) and not data[key] is bool: return {"ok": false, "error": "操作确认无效。"}
	var action := String(data.get("action", ""))
	if a.vehicle: return {"ok": false, "error": "车辆正在行驶。"}
	var ctx := prepare(a)
	var unit := 0
	if action == "bag_move" or (action in ["give", "drop", "item", "hot"] and data.has("uid")):
		unit = sim.inventory.unit_index(a.id, String(data.get("item", "")), data.get("uid", ""))
		if unit < 0 or (action == "give" and unit != 0):
			return {"ok": false, "error": "物品已经变动，请重新选择。"}
	if action in ["cancel", "terminal", "mic"] and data.get("operation_id", "") != operation_id(a): return {"ok": false, "error": "操作窗口已变化，请使用当前窗口。"}
	if (a.feature(&"story.knife") as KnifeModule).captured() and action not in ["item", "hot", "bag_move", "bag_sort", "cancel"]: return {"ok": false, "error": "我被抓住了，只能摸向背包。"}
	if not a.choice.is_empty() and action not in ["choice", "cancel"]: return {"ok": false, "error": "请先完成当前选择。"}
	match action:
		"debug_recover", "debug_teleport":
			if a.id != sim.room.host_id: return {"ok": false, "error": "只有房主可执行影响玩法的调试操作。"}
			if action == "debug_teleport":
				var target := sim.actor(String(data.get("to", "")))
				if target == null or target.fate().over() or target.vehicle: return {"ok": false, "error": "传送目标无效。"}
				(a.feature(&"anomaly.world") as AnomalyModule).end_now()
				sim.travel(a, target.location(), target.pose)
			else:
				a.school().san = 100.0
				a.school().viol = 0.0
				a.school().stam = a.school().stamina_max()
			sim.room.debug_run = true
			for member: CooperativeActor in sim.active_actors(): member.event("notice", {"text": "房主使用了调试操作，本局已标记为调试合作。"})
		"interact": interact(a)
		"choice":
			if data.get("choice_id") != a.choice.get("id", -1): return {"ok": false, "error": "这个问题已结束，请回答当前问题。"}
			if not SaveSchema.is_integer(data.get("index"), -1, 32): return {"ok": false, "error": "选项无效。"}
			choose(a, int(data["index"]))
		"cancel":
			if data.get("choice_id", -1) != a.choice.get("id", -1): return {"ok": false, "error": "这个选择已过期。"}
			if a.choice.get("source") == "day": (a.feature(&"school.days") as DayModule).answer(-1, ctx)
			a.choice.clear()
			a.terminal = false
			(a.feature(&"phone.network") as PhoneModule).terminal_open = false
			cancel_actor_jobs(a)
		"game_start":
			var phone := a.feature(&"phone.network") as PhoneModule
			if data.get("game") != "plane" or not phone.available() or ctx["busy"] or not a.activities.game.is_empty(): return {"ok": false, "error": "现在不能开始小游戏。"}
			a.activities.start("plane", new_offer_id())
		"game_input":
			if not a.activities.command(data): return {"ok": false, "error": "小游戏已结束。"}
		"game_close":
			if data.get("game_id") != a.activities.id or a.activities.id.is_empty(): return {"ok": false, "error": "小游戏已结束。"}
			if a.activities.game == "snake": a.school().change_san(a.activities.snake.gain(float(a.school().pressure()["rest"])), -INF, 100.0)
			a.activities.close()
		"camera_flash":
			var phone := a.feature(&"phone.network") as PhoneModule
			if not phone.available() or sim.calendar.seconds - a.activities.flash_at < 1.0: return {"ok": false, "error": "相机尚未就绪。"}
			a.activities.flash_at = sim.calendar.seconds
			var watcher := a.watcher()
			var patrol := sim.patrol.main
			if patrol.pat["state"] == "walk" and patrol.pat["transition"] == null and not watcher.hide["on"] and sim.physics.sees_point(a, patrol.position(), watcher.sight_range() * CameraModule.FLASH_SEE * CampusGeometry.U2M):
				watcher.pat["lock"] = maxf(float(watcher.pat["lock"]), CameraModule.FLASH_LOCK)
				sim.patrol.report(a)
		"warning_seen":
			var weird := a.feature(&"anomaly.world") as AnomalyModule
			if weird.warning_visible(): weird.warning_seen(true)
		"item":
			var item := String(data.get("item", ""))
			var source := String(data.get("source", "bag"))
			if source == "hot":
				var cell := int(a.bag().placements().get(BagPacking.stack_key(item, unit), [-1])[0])
				if BagPacking.hand_slot(cell, a.bag().capacity()) < 0: return {"ok": false, "error": "这件物品已经不在手里。"}
			if not stories.item(a, item, source):
				var before := a.bag().count(item)
				var effect := a.bag().use(item, a.school().tsec, unit)
				if a.bag().count(item) < before: sim.inventory.take_uid(sim.inventory.owners[a.id], item, unit)
				apply_result(a, effect, unit)
		"drop", "pack_drop":
			var pack := action == "pack_drop"
			var item := String(data.get("item", ""))
			if a.bag().is_bound(item): return {"ok": false, "error": "科技党的随身手机无法丢弃。"}
			if CooperativePhysics.private_world(a.location()) or a.location() in ElevatorModule.RIDE_ROOMS or a.vehicle:
				return {"ok": false, "error": "先回到校园，再放下物品。"}
			var route := a.feature(&"story.routes") as RoutesModule
			var room_data: Variant = CampusData.rooms().get(a.location())
			var point := a.point(CampusData.rooms())
			var offering := not pack and route.can_offer_item(room_data, point, a.school().tsec)
			var site := {}
			if not offering:
				site = _ground_site(a, pack)
				if site.is_empty(): return {"ok": false, "error": "脚边没有可放置的地面。"}
			var dropped := sim.inventory.drop_pack(a, site) if pack else sim.inventory.drop(a, item, site, offering, unit)
			if not dropped: return {"ok": false, "error": "无法放下。请检查物品是否还在身上、脚边是否有空位。"}
			if offering:
				route.offer_item(room_data, point, a.school().tsec, a.school().day)
				a.hidden_history["beast"] = true
				drain(a, "routes")
		"pickup":
			if a.watcher().hide["on"]: return {"ok": false, "error": "先离开藏身处。"}
			if not sim.inventory.pickup(a, String(data.get("uid", "")), sim.reachable):
				var notices := a.bag().take_notices()
				return {"ok": false, "error": notices[notices.size() - 1] if not notices.is_empty() else "物品已被拿走或无法触及。"}
		"give":
			var other := sim.actor(String(data.get("to", "")))
			if other == null or other.vehicle or other.id not in sim.room.alive_ids() or not sim.room.members[other.id]["connected"]: return {"ok": false, "error": "这位队友暂时无法接收物品。"}
			if not sim.physics.can_exchange(a, other): return {"ok": false, "error": "请走到队友身边（2 米内），并打开中间的门。"}
			var item := String(data.get("item", ""))
			if a.bag().is_bound(item): return {"ok": false, "error": "科技党的随身手机无法交给队友。"}
			if not sim.inventory.transfer(a, other, item, sim.physics.can_exchange): return {"ok": false, "error": "交付失败：请确认仍持有该物品，且队友背包可以接收。"}
			a.event("notice", {"text": "已将「%s」交给 %s。" % [a.bag().item_name(item), sim.room.members[other.id]["name"]]})
			other.event("notice", {"text": "%s 交给你「%s」。" % [sim.room.members[a.id]["name"], other.bag().item_name(item)]})
		"bag_move":
			var cell: Variant = data.get("cell")
			var rotated: Variant = data.get("rotated")
			if not SaveSchema.is_integer(cell, 0, BagPacking.POCKET_CELL) or not rotated is bool:
				return {"ok": false, "error": "背包摆放位置无效。"}
			var stack := BagPacking.stack_key(String(data.get("item", "")), unit)
			if not a.bag().move_stack(stack, int(cell), rotated):
				return {"ok": false, "error": "物品已经移动，或这里放不下。"}
		"bag_sort":
			a.bag().sort_grid()
		"hot":
			if not SaveSchema.is_integer(data.get("index"), 0, 1): return {"ok": false, "error": "手持栏无效。"}
			var slot := int(data["index"])
			var stow := bool(data.get("stow", false))
			if stow and (not data.has("uid") or a.bag().hot[slot] != data.get("item") or a.bag().hot_unit(slot) != unit):
				return {"ok": false, "error": "手里的物品已经变动。"}
			if not a.bag().set_hot(slot, null if stow else data.get("item"), unit):
				return {"ok": false, "error": "这里放不下该物品。"}
		"lesson":
			if lease(a, "investigation") and (a.feature(&"story.investigation") as InvestigationModule).open_desk(): drain(a, "investigation")
			else:
				(a.feature(&"school.days") as DayModule).press(ctx)
				drain(a, "day")
		"think":
			if lease(a, "facilities"):
				(a.feature(&"campus.facilities") as FacilitiesModule).think()
				drain(a, "facilities")
		"notes_focus":
			var notebook := a.feature(&"story.investigation") as InvestigationModule
			notebook.set_context(CooperativeContext.investigation(a, ctx, true))
			if notebook.set_focus(String(data.get("route", ""))): sim.checkpoint_requested.emit()
		"seat_card":
			var offer := a.school().read_seat_card(a.location(), ctx["w"])
			if offer.is_empty(): return {"ok": false, "error": "坐回自己的座位，才够得着桌上的名牌。"}
			a.hand_action("card", "seat_card")
			var notebook := a.feature(&"story.investigation") as InvestigationModule
			if notebook.open_desk(): drain(a, "investigation")
			_choice(a, "seat_card", offer)
		"desk":
			if lease(a, "investigation"):
				(a.feature(&"story.investigation") as InvestigationModule).open_desk()
				drain(a, "investigation")
		"phone":
			var phone := a.feature(&"phone.network") as PhoneModule
			match String(data.get("operation", "")):
				"wireless": phone.toggle_wireless()
				"download": phone.toggle_download()
				"sync":
					if phone.available() and phone.device["network"]: (a.feature(&"story.routes") as RoutesModule).sync("phone")
				_: return {"ok": false, "error": "手机操作无效。"}
			drain(a, "phone")
			drain(a, "routes")
		"terminal":
			if not a.terminal or not lease(a, "terminal"): return {"ok": false, "error": "终端已被其他玩家占用。"}
			var text := String(data.get("line", "")).left(256)
			var phone := a.feature(&"phone.network") as PhoneModule
			phone.run_line(text)
			termination_owner = a.id
			drain(a, "phone")
		"mic":
			if sim.lease_owner("broadcast") != a.id: return {"ok": false, "error": "请先走到广播台。"}
			if data.has("paper"): (a.feature(&"story.broadcast") as BroadcastModule).select(String(data["paper"]))
			(a.feature(&"story.broadcast") as BroadcastModule).hold(bool(data.get("held", false)))
		"lift_close": _lift_for(a).close_door(a.location(), ctx["w"])
		_: return {"ok": false, "error": "未知联机操作。"}
	for text: String in a.bag().take_notices(): a.event("notice", {"text": text})
	return {"ok": true}


func interact(a: CooperativeActor) -> void:
	if not a.school().seated and stories.interact(a): return
	var weird := a.feature(&"anomaly.world") as AnomalyModule
	if weird.near_roster():
		weird.use_roster(a.bag().has("pen") or a.bag().has("chalk"))
		drain(a, "anomaly")
		return
	if bool(a.watcher().hide["on"]):
		apply_result(a, a.watcher().hide_out())
		return
	if a.school().reconcile_seat(a.location(), a.pose):
		var door := sim.campus().aimed_door(a.location(), a.pose, CameraMotion.SEATED_EYE)
		if not door.is_empty(): apply_result(a, sim.campus().use_door(a.location(), a.pose, door))
		else: apply_result(a, a.school().stand_up())
		return
	var body := a.feature(&"body.injury") as BodyModule
	if body.ask_vault() or body.use_clinic():
		drain(a, "body")
		return
	var p: Array = a.pose["position"]
	var feet := Vector3(p[0], p[1], p[2])
	var look := Basis.from_euler(Vector3(float(a.pose["pitch"]), float(a.pose["yaw"]), 0)) * Vector3.FORWARD
	var region: CampusWorld = sim.physics.geometry[CooperativePhysics.instance_key(a)]
	var pick := CooperativeGround.target(CooperativeGround.local_entries(sim.inventory.ground, a.location(), sim.physics.space), feet, feet + Vector3.UP * CameraMotion.EYE, look, region.ground_visible)
	if pick >= 0 and pick < sim.inventory.ground.size():
		sim.inventory.pickup(a, String(sim.inventory.ground[pick]["uid"]), sim.reachable)
		return
	var radio := a.feature(&"story.broadcast") as BroadcastModule
	if lease(a, "broadcast", true):
		if radio.use_here():
			drain(a, "broadcast")
			return
		if not radio.held: sim.release_source("broadcast", a.id)
	var visit := a.feature(&"story.exchange") as ExchangeModule
	var escort_owner := sim.lease_owner("exchange") == a.id
	if lease(a, "exchange", true):
		if visit.use_here():
			drain(a, "exchange")
			return
		if not escort_owner or visit.s["phase"] != "escort": sim.release_source("exchange", a.id)
	var here := a.point(CampusData.rooms())
	var engine := _lift_for(a)
	if a.location() in ElevatorModule.RIDE_ROOMS or engine.in_cabin(a.location(), here):
		var host := _lift_host(a)
		if String(lift_owners.get(host, "")).is_empty() or lift_owners[host] == a.id:
			lift_owners[host] = a.id
			apply_result(a, engine.use_at(a.location(), here))
		else: a.event("notice", {"text": "队友正在操作电梯面板。"})
		return
	apply_result(a, sim.campus().interact_at(a.location(), a.pose))


func apply_result(a: CooperativeActor, result: Dictionary, unit: int = 0) -> void:
	if result.is_empty(): return
	if result.has("observation"):
		var site: Dictionary = result.observation
		if site.id == "lab1" and not sim.lease("investigation|lab1:paper", a.id):
			a.event("notice", {"text": "队友正握着打孔杆。"})
			return
		var notebook := a.feature(&"story.investigation") as InvestigationModule
		notebook.set_context(CooperativeContext.investigation(a))
		notebook.observe(site)
		drain(a, "investigation")
		return
	if result.has("hand_action"):
		a.hand_action(result.hand_action, result.hand_action)
	if result.has("door"):
		var key_item := String(result.door.get("item", ""))
		a.hand_action("key" if not key_item.is_empty() else "door", key_item, {"door": result.door})
	for key: String in ["notice", "toast"]:
		if result.has(key): a.event("notice", {"text": result[key]})
	if result.has("pose"): a.pose = result["pose"].duplicate(true)
	if result.has("x") and result.has("y"):
		var at := CampusGeometry.to_scene(CampusData.rooms().get(a.location()), Vector2(float(result["x"]), float(result["y"])))
		a.pose["position"] = [at.x, a.pose["position"][1], at.y]
		if result.has("ang"):
			a.pose["yaw"] = CampusGeometry.yaw_from_ang(float(result["ang"]))
			a.input["yaw"] = a.pose["yaw"]
	if result.has("travel"): sim.travel(a, String(result["travel"]["world"]), result["travel"]["pose"], bool(result["travel"].get("seamless", false)))
	if result.has("choice"): _choice(a, "lift", result["choice"])
	if result.has("seat"):
		var seat: Array = result["seat"]
		var id := "%s:%d:%d" % [a.location(), int(seat[0]), int(seat[1])]
		for other: CooperativeActor in sim.active_actors():
			if other.id != a.id and other.school().seated and other.school().seat_id == id:
				a.event("notice", {"text": "这个座位已经有人了。"})
				return
		apply_result(a, a.school().sit(a.location(), int(seat[0]), int(seat[1])))
	if result.has("search"):
		var seat_id := "%s:%d:%d" % [a.location(), int(result["search"][0]), int(result["search"][1])]
		if seat_id == a.own_seat:
			apply_result(a, {"seat": result["search"]})
			return
		var reserved := false
		for person: CooperativeActor in sim.active_actors(): reserved = reserved or person.own_seat == seat_id
		if not reserved and (a.feature(&"school.classmates") as ClassmatesModule).occupied(a.location(), int(result["search"][0]), int(result["search"][1])):
			a.event("notice", {"text": "这个座位坐着同学。"})
			return
		if not sim.inventory.search(a, a.location(), int(result["search"][0]), int(result["search"][1]), a.point(CampusData.rooms())): a.event("notice", {"text": "队友正在翻找这里。"})
	if result.has("hide"):
		for other: CooperativeActor in sim.active_actors():
			if other.id != a.id and other.location() == a.location() and bool(other.watcher().hide["on"]) and [other.watcher().hide["c"], other.watcher().hide["r"]] == result["hide"]: return
		apply_result(a, a.watcher().hide_in(int(result["hide"][0]), int(result["hide"][1])))
		sim.patrol.lockers[a.id] = a.watcher().pat["lockerMemory"].duplicate(true)
		if sim.patrol.target == a.id:
			sim.patrol.main.pat["lastSeen"] = a.watcher().pat["lastSeen"]
		for e: Dictionary in a.watcher().take_events(): apply_event(a, "patrol", e)
	if result.has("elevator"): apply_result(a, _lift_for(a).use_at(a.location(), a.point(CampusData.rooms())))
	var routes := a.feature(&"story.routes") as RoutesModule
	if result.has("terminal"):
		if a.location() == "admin3": routes.use_data(a.location())
		else: routes.use_terminal(a.location(), a.bag().has("usb") or a.talent().has("code"), a.school().day, a.bag().has("usb"))
		drain(a, "routes", {"cell": result.cell} if result.has("cell") else {})
	if result.has("gate"):
		if result["gate"] == "n" and cyber_unlocked:
			finish_route(a, "cyber")
		elif lease(a, "routes"):
			routes.use_gate(String(result["gate"]), a.school().day, a.school().seat_card)
			drain(a, "routes")
	if result.has("trash"):
		routes.use_trash(a.location(), a.school().day)
		drain(a, "routes")
	if result.has("facility"):
		var f: Array = result["facility"]
		if String(f[0]) in ["B", "G"] and routes.open_stall(a.location()):
			drain(a, "routes")
			return
		var notebook := a.feature(&"story.investigation") as InvestigationModule
		if not result.get("supply_checked", false) and (String(f[0]) == "M" or (String(f[0]) == "k" and a.location() == "guard1")):
			if lease(a, "investigation"):
				if notebook.supply_offer(a.location()):
					drain(a, "investigation")
					a.choice["facility_after"] = f.duplicate()
					return
				release_finished(a, "investigation")
		if a.location() == "lab3" and String(f[0]) in ["n", "K"]:
			if lease(a, "terminal"):
				var at := CampusGeometry.tile_center(CampusData.rooms()["lab3"], int(f[1]), int(f[2]))
				(a.feature(&"phone.network") as PhoneModule).computer_menu(at.x, at.y)
				drain(a, "phone")
		elif lease(a, "facilities"):
			(a.feature(&"campus.facilities") as FacilitiesModule).use(CampusData.rooms().get(a.location()), String(f[0]), int(f[1]), int(f[2]))
			drain(a, "facilities")
	if result.has("podium"):
		if CampusGeometry.is_handover_podium(CampusData.campus(), a.location(), result["podium"]):
			if not lease(a, "investigation"): return
			(a.feature(&"story.investigation") as InvestigationModule).notice()
			drain(a, "investigation")
		else:
			sim.inventory.prepare_search(a)
			apply_result(a, a.bag().podium(a.location(), int(result["podium"][0]), int(result["podium"][1])))
			sim.inventory.finish_search(a)
	if result.has("facility_item") and lease(a, "facilities"):
		(a.feature(&"campus.facilities") as FacilitiesModule).use_item(String(result["facility_item"]))
		drain(a, "facilities")
	if result.has("rest") and lease(a, "facilities"):
		(a.feature(&"campus.facilities") as FacilitiesModule).rest(String(result["rest"]))
		drain(a, "facilities")
	if result.has("leave") and a.school().use_leave() and a.bag().remove("leave", unit):
		sim.inventory.take_uid(sim.inventory.owners[a.id], "leave", unit)
	if result.has("phone"): a.event("phone")
	if result.has("chalk") and lease(a, "marks"):
		(a.feature(&"campus.marks") as MarksModule).use_chalk()
		drain(a, "marks")
	if result.has("medkit"):
		sim.inventory.reconcile(a)
		var body := a.feature(&"body.injury") as BodyModule
		var uid := sim.inventory.current_uid(a.id, "medkit", unit)
		if body.treat == null and not uid.is_empty() and body.use_medkit(unit):
			body.treat["uid"] = uid
		drain(a, "body")
	if result.has("car"):
		var garage := a.feature(&"garage.world") as GarageModule
		var spot := Vector2i(int(result["car"][0]), int(result["car"][1]))
		if garage.can_board(spot.x, spot.y):
			passengers.append(a.id)
			_enter_vehicle(a)
			sim.checkpoint_requested.emit()
		elif lease(a, "garage"):
			garage.inspect_car(spot.x, spot.y)
			drain(a, "garage")
	if result.has("car_key"): a.event("notice", {"text": "钥匙车牌：" + (a.feature(&"garage.world") as GarageModule).key_label()})
	if result.has("coin"):
		if (a.feature(&"garage.world") as GarageModule).throw_coin(): a.bag().remove("coin")
		drain(a, "garage")
	if result.has("san"): a.school().change_san(float(result["san"]), 0.0)
	if result.has("maze_enter"): stories.enter_maze(a)


func _choice(a: CooperativeActor, source: String, e: Dictionary) -> void:
	var data := e.duplicate(true)
	data["source"] = source
	data["id"] = a.event_sequence + 1
	if SOURCES.has(source) and "_pending" in a.feature(SOURCES[source]): data["pending"] = a.feature(SOURCES[source]).get("_pending")
	if data.get("pending") is Dictionary: data["pending"] = data["pending"].duplicate(true)
	if e.has("timer") or e.has("timeout"): data["remaining"] = float(e.get("timer", e.get("timeout", 0)))
	a.choice = data
	a.clear_input()
	a.event("choice", {"id": data["id"]})


func choose(a: CooperativeActor, index: int) -> void:
	if a.choice.is_empty(): return
	var choice := a.choice.duplicate(true)
	var source := String(choice["source"])
	if index >= (choice.get("labels", []) as Array).size(): return
	a.choice.clear()
	var ctx := prepare(a)
	if choice.has("pending") and SOURCES.has(source): a.feature(SOURCES[source]).set("_pending", choice["pending"])
	if source == "garage": (a.feature(&"garage.world") as GarageModule).job = garage_jobs.get(a.id)
	match source:
		"paper_gate":
			(a.feature(&"story.routes") as RoutesModule).return_paper(a.school().seat_card, choice, index, a.location(), ctx["w"])
			drain(a, "routes")
		"seat_card":
			if index == 0 and choice.has("target"):
				var text := a.school().sign_seat_card(a.location(), ctx["w"], choice["target"], choice["leave"])
				a.event("notice", {"text":text})
				sim.checkpoint_requested.emit()
		"paper":
			if index == 0: (a.feature(&"story.paper_plane") as PaperPlaneModule).fold()
			else: (a.feature(&"story.paper_plane") as PaperPlaneModule).fail("drop")
		"body":
			if index == 0: (a.feature(&"body.injury") as BodyModule).vault()
		"lift":
			if index >= 0 and index < choice.get("values", []).size():
				var engine := _lift_for(a)
				var before := a.location()
				var result := engine.press(choice["values"][index], a.location(), a.pose)
				_lift_result(engine, _lift_host(a), a, before, result)
		"routes": (a.feature(&"story.routes") as RoutesModule).choose(index, a.fate().diff)
		"phone":
			var phone := a.feature(&"phone.network") as PhoneModule
			if choice.get("menu") == "phone": phone.phone_choose(index)
			else: phone.computer_choose(index, float(choice.get("x", 0)), float(choice.get("y", 0)))
		"day":
			if choice.get("menu") == "lesson": (a.feature(&"school.days") as DayModule).answer(index, ctx)
			elif index == 1: apply_result(a, a.school().stand_up())
		"anomaly":
			var ids: Array = choice.get("ids", [])
			if not ids.is_empty(): (a.feature(&"anomaly.world") as AnomalyModule).choose(String(ids[index if index >= 0 else 0]))
		_:
			if SOURCES.has(source): a.feature(SOURCES[source]).call("choose", index)
	if source == "garage":
		var garage := a.feature(&"garage.world") as GarageModule
		if garage.job != null: garage_jobs[a.id] = garage.job
		garage.job = null
	if SOURCES.has(source): drain(a, source)
	if index == 2 and choice.has("facility_after"): apply_result(a, {"facility": choice["facility_after"], "supply_checked": true})
	if a.choice.is_empty() and source not in ["garage", "broadcast", "exchange", "phone"]: sim.release_source(source, a.id)


func drain(a: CooperativeActor, source: String, hand_contact: Dictionary = {}) -> void:
	if not SOURCES.has(source): return
	if source in ["knife", "inception", "maze", "paper", "gaze", "tales", "rules"]:
		stories.flush(a, source)
		return
	var m := a.feature(SOURCES[source])
	for e: Dictionary in m.call("take_events"):
		if e.kind == "hand_action" and not hand_contact.is_empty(): e.contact = hand_contact
		apply_event(a, source, e)
	release_finished(a, source)


func apply_event(a: CooperativeActor, source: String, e: Dictionary) -> void:
	match String(e["kind"]):
		"hand_action": a.hand_action(e.action, e.get("item", ""), e.get("contact", {}))
		"map":
			if source == "facilities": a.hand_action("map", "map")
		"stair_promise": a.school().seat_card.stair_promise = true
		"paper_gate": _choice(a, "paper_gate", e)
		"gate_chime": a.event("sound", {"cue": "ui.beep"})
		"smile", "sound": a.event(String(e["kind"]), e)
		"step":
			if source == "garage":
				for person: CooperativeActor in sim.active_actors():
					if person.location() == GarageModule.ROOM and not person.fate().over(): person.event("garage_step", e)
		"notice", "toast", "say": a.event("notice", {"text": String(e.get("text", ""))})
		"san", "rest_gain", "hurt":
			var amount := float(e.get("amount", 0.0))
			if e["kind"] == "hurt": amount = -amount
			if e["kind"] == "rest_gain": amount = snappedf(float(e["base"]) * float(a.school().pressure()["rest"]), 0.1)
			a.school().change_san(amount, float(e.get("min", 0.0)), float(e.get("max", 100.0)))
		"stamina": a.school().change_stamina(float(e["amount"]))
		"violation": a.school().add_violation(float(e["amount"]))
		"remove_item", "remove": a.bag().remove(String(e["id"]))
		"give":
			if a.bag().add(String(e["id"])) and source == "body":
				(a.feature(&"body.injury") as BodyModule).gave_medkit(String(e["day"]))
		"land":
			var outside := CampusData.layout("out")
			var room: Dictionary = CampusData.rooms()[e["room"]]
			var landing := CampusLandmarks.bridge_landing(outside, sim.patrol.main.nav, room.get("host", ""), int(e["side"]))
			if landing.is_finite():
				sim.travel(a, "out", {"position": [landing.x, landing.y, landing.z], "yaw": a.pose["yaw"], "pitch": 0.0})
		"choice": _choice(a, source, e)
		"kill": kill(a, String(e.get("msg", e.get("text", ""))), String(e["fx"]), String(e["source"]), true, bool(e.get("retargeted", false)))
		"save": sim.checkpoint_requested.emit()
		"record":
			var notebook := a.feature(&"story.investigation") as InvestigationModule
			notebook.set_context(CooperativeContext.investigation(a))
			notebook.record(String(e["id"]), String(e["text"]), String(e.get("record_kind", "事实")), String(e.get("source", "")))
			if e["id"] == "parking": a.school().seat_card.check_counterfoil(a.school().active_seconds)
		"ending":
			if source == "phone" and e["id"] == "cyber":
				if cyber_unlocked: return
				cyber_unlocked = true
				for member: CooperativeActor in sim.active_actors():
					if not member.fate().over(): member.event("notice", {"text": "服务器已停机。想离开的人可以去北门闸机。"})
				sim.checkpoint_requested.emit()
			else: finish_route(a, String(e["id"]))
		"travel":
			var world := String(e["world"])
			var pose := sim.spawn(world)
			if e.has("x"):
				var at := CampusGeometry.to_scene(CampusData.rooms().get(world), Vector2(float(e["x"]), float(e["y"])))
				pose = {"position": [at.x, 0.05, at.y], "yaw": CampusGeometry.yaw_from_ang(float(e.get("ang", 0))), "pitch": 0.0}
			sim.travel(a, world, pose)
		"advance", "advance_time": pass # Personal activities leave the shared clock running.
		"permit": a.school().leave_until = maxf(a.school().leave_until, float(e["until"]))
		"outing": a.school().grant_outing(false)
		"chalk": a.bag().add("chalk")
		"supply":
			if a.bag().add("pill") and e.get("pay", false): a.bag().remove("coin")
		"spots":
			for name: String in e["names"]: (a.feature(&"campus.facilities") as FacilitiesModule).spots[name] = true
		"anomaly_lock": (a.feature(&"anomaly.world") as AnomalyModule).lock_forecast()
		"anomaly_end": (a.feature(&"anomaly.world") as AnomalyModule).end_now()
		"bell":
			for listener: CooperativeActor in sim.active_actors():
				if listener.location() == a.location():
					listener.event("sound", {"cue": "event.bigBell", "options": {"k": e.get("strength", 1.0)}})
		"exam_start":
			for other: CooperativeActor in sim.active_actors(): other.school().exam_start()
		"later": a.pending.append({"kind": "portal_ask", "world": a.location(), "left": float(e["seconds"])})
		"reveal": sim.patrol.report(a)
		"sync":
			(a.feature(&"story.routes") as RoutesModule).sync("phone")
			drain(a, "routes")
		"terminal": a.terminal = true
		"fact":
			if source == "marks" and e.has("sym"):
				var marks := a.feature(&"campus.marks") as MarksModule
				a.hand_action("chalk", "chalk", {"mark": marks.marks.back()})
			if source == "facilities" and e.get("key") == "pc": a.activities.start("snake", new_offer_id())
		"rest_pc":
			(a.feature(&"campus.facilities") as FacilitiesModule).rest("pc")
			drain(a, "facilities")
		"car_ready": _start_car(a)
		"mic":
			a.mic = true
			a.event("mic")
		"job": _radio_job = {"owner": a.id, "index": int(e["index"]), "left": float(e["seconds"]), "world": a.location(), "pose": a.pose.duplicate(true)}
		"guard":
			(a.feature(&"campus.facilities") as FacilitiesModule)._guard()
			drain(a, "facilities")
		"turn":
			a.pose["yaw"] = wrapf(float(a.pose["yaw"]) + float(e["angle"]), -PI, PI)
			a.input["yaw"] = a.pose["yaw"]
		_: pass # Presentation-only sounds/facts do not mutate cooperative authority.


func kill(a: CooperativeActor, message: String, fx: String, source: String, capture_allowed: bool = true, retargeted: bool = false) -> void:
	if a.fate().over(): return
	if source == "assimilation" and a.school().tt >= 100:
		a.fate().trigger_ending("false_normal")
		a.fate().dead = true
		cancel_actor_jobs(a)
		sim.room.death(a.id)
		sim.inventory.recover(a)
		sim.checkpoint_requested.emit()
		return
	var knife := a.feature(&"story.knife") as KnifeModule
	if capture_allowed and source == "patrol":
		if knife.captured(): return
		if knife.catch_player(a.bag().has("small_knife"), message, retargeted):
			cancel_actor_jobs(a)
			a.event("capture", {"text": KnifeModule.CAPTURE_NOTICE})
			return
	var elixir := a.bag().has("elixir")
	var immune := not elixir and a.talent().prevent_death()
	var result := a.fate().kill(message, fx, source, {"day": a.school().day, "has_elixir": elixir, "immune": immune, "retargeted": retargeted})
	if result.has("protected"):
		if elixir: a.bag().remove("elixir")
		a.school().survive(source)
		if sim.patrol.target == a.id: sim.patrol.main.rescued()
		if source.begins_with("garage") or source == "car_entry": (a.feature(&"garage.world") as GarageModule).rescued()
		(a.feature(&"anomaly.world") as AnomalyModule).end_now()
		a.event("protection",{"by":String(result.protected),"source":source})
		a.event("notice", {"text": result["notice"]})
		return
	knife.cap.clear()
	a.death_elapsed = 0.0
	cancel_actor_jobs(a)
	(a.feature(&"dlc.campus_rules") as RulesDlcModule).fact({"kind": "death", "source": source})
	stories.flush(a, "rules")
	a.death_id = "%s:%s:%d" % [sim.room.epoch, a.id, a.event_sequence + 1]
	a.event("death", {"fx": fx, "source": source, "text": message})
	for other: CooperativeActor in sim.active_actors():
		if other != a and not other.fate().over() and other.location() == a.location():
			other.event("death_echo",{"source":source,"fx":fx,"world":a.location(),"position":a.pose.position})
	if not a.fate().wake_pending:
		sim.room.death(a.id)
		sim.inventory.recover(a)


func _classroom_witnesses(owner: CooperativeActor, stamp: String) -> void:
	var seat := owner.school()._seat(owner.own_seat)
	if seat.is_empty(): return
	var place: Dictionary = seat["seated"]
	var at := Vector2(place["x"], place["y"])
	var room: Dictionary = CampusData.rooms()["teach1"]
	var witnesses: Array[CooperativeActor] = []
	for other: CooperativeActor in sim.active_actors():
		if other.location() != "teach1" or other.fate().over(): continue
		var where := other.point(CampusData.rooms())
		if where.distance_squared_to(at) < 4.5 * 4.5 or (other.school().seated and other.school().seat_id == owner.own_seat): return
		if other == owner or not sim.room.members[other.id]["connected"]: continue
		var col := floori((where.x - float(room["ox"])) / float(room["tw"]))
		var row := floori((where.y - float(room["oy"])) / float(room["th"]))
		if AtmosModule.class_index(col, row) == AtmosModule.class_index(seat["c"], seat["r"]): witnesses.append(other)
	if witnesses.is_empty(): return
	var person := owner.session.character_id
	var names := PackedStringArray()
	for witness: CooperativeActor in witnesses:
		names.append(StudentCast.PEOPLE[witness.session.character_id]["name"])
		witness.event("seat_witness", {"person": person, "seat": owner.own_seat, "x": at.x, "y": at.y,
			"expires": witness.school().active_seconds + 6.0})
	var notebook := owner.feature(&"story.investigation") as InvestigationModule
	notebook.set_context(CooperativeContext.investigation(witnesses[0]))
	notebook.record("witness:%s:%s" % [person, stamp], "%s，%s听见%s的座位上有人应了一声「到」。" % [RollcallCard.stamp(stamp), "、".join(names), StudentCast.PEOPLE[person]["name"]], "事实", "教学楼一楼 · 教室")


func finish_route(a: CooperativeActor, route: String) -> void:
	if a.fate().over() or not sim.room.escape(a.id, route): return
	a.fate().ended = route
	cancel_actor_jobs(a)
	(a.feature(&"dlc.campus_rules") as RulesDlcModule).fact({"kind": "ending", "legit": not sim.room.debug_run, "fake": false})
	stories.flush(a, "rules")
	sim.inventory.recover(a)
	sim.physics.remove_actor(a.id)
	a.event("ending", {"route": route})
	sim.checkpoint_requested.emit()


func disconnected(id: String) -> void:
	if sim.actors.has(id): cancel_actor_jobs(sim.actor(id))
	if driver == id:
		for other: String in passengers:
			if other != id and sim.room.members[other]["connected"] and not sim.actor(other).fate().dead:
				driver = other
				break
	for host: String in lift_owners.keys():
		if lift_owners[host] == id: lift_owners.erase(host)
	if driver == id:
		(sim.shared[&"garage.world"] as GarageModule).cancel_chase()
		_disembark()


func departed(id: String) -> void:
	passengers.erase(id)
	for host: String in lift_riders: lift_riders[host].erase(id)
	_escort_lag.erase(id)
	_escort_lost.erase(id)
	anomaly_participants.erase(id)
	var a := sim.actor(id)
	if a != null:
		a.vehicle = false
		a.pending.clear()
		a.watcher().hide["on"] = false
		a.tunnel_return.clear()
		a.locker.reset()
	if driver == id or (not driver.is_empty() and not sim.is_participating(driver)):
		driver = ""
		for other: String in passengers:
			if sim.is_participating(other) and sim.room.members[other]["connected"] and not sim.actor(other).fate().over():
				driver = other
				break
		if driver.is_empty():
			(sim.shared[&"garage.world"] as GarageModule).cancel_chase()
			_disembark()


func cancel_actor_jobs(a: CooperativeActor, stop_movement: bool = true) -> void:
	a.activities.close()
	if _radio_job.get("owner") == a.id: _radio_job.clear()
	if sim.lease_owner("broadcast") == a.id: (sim.shared[&"story.broadcast"] as BroadcastModule).hold(false)
	garage_jobs.erase(a.id)
	(a.feature(&"phone.network") as PhoneModule).terminal_open = false
	a.terminal = false
	sim.release(a.id, stop_movement)


func _lift_host(a: CooperativeActor) -> String:
	return "lab" if a.location().begins_with("lab") or a.location() == "lift_lab" else "teach"


func _lift_for(a: CooperativeActor) -> ElevatorModule:
	return lift_engines[_lift_host(a)]


func _lift_result(engine: ElevatorModule, host: String, a: CooperativeActor, from: String, result: Dictionary) -> void:
	if not result.has("travel"):
		apply_result(a, result)
		return
	if sim.physics.space != null: sim.physics.space.update_lifts(engine, host)
	var destination := String(result["travel"]["world"])
	var riders: Array = []
	for other: CooperativeActor in sim.active_actors():
		if other.location() != from or other.fate().over(): continue
		if from == "lift_" + host or engine.in_cabin(from, other.point(CampusData.rooms())): riders.append(other.id)
	lift_riders[host] = riders
	for id: String in riders:
		var other := sim.actor(id)
		var local: Variant = engine.local(from, other.point(CampusData.rooms()))
		if local == null: local = Vector2(-1.1, 0)
		var w := engine.world(destination, clampf(local.x, -1.61, -0.84), clampf(local.y, -0.41, 0.41))
		var ang := engine._turn(from, destination, CampusGeometry.ang_from_yaw(float(other.pose["yaw"])))
		sim.travel(other, destination, engine._pose(destination, w, ang, float(other.pose["pitch"])), bool(result["travel"].get("seamless", false)))


func _lift_tick(dt: float) -> void:
	for host: String in ElevatorModule.HOSTS:
		var engine: ElevatorModule = lift_engines[host]
		var car: Dictionary = engine.lifts[host]
		for person: CooperativeActor in sim.active_actors():
			if person.fate().over(): continue
			var floor_id := host + str(int(car["floor"]))
			if person.location() == floor_id and engine._in_doorway(floor_id, person.point(CampusData.rooms())):
				car["dir"] = 1
				car["hold"] = maxf(1, float(car["hold"]))
		var pilot: CooperativeActor
		var owner := String(lift_owners.get(host, ""))
		if sim.is_participating(owner) and not sim.actor(owner).fate().over(): pilot = sim.actor(owner)
		if pilot == null:
			for a: CooperativeActor in sim.active_actors():
				if a.fate().over() or _lift_host(a) != host: continue
				if a.location() == "lift_" + host or engine.in_cabin(a.location(), a.point(CampusData.rooms())):
					pilot = a
					break
		if pilot != null:
			var from := pilot.location()
			_lift_result(engine, host, pilot, from, engine.step(dt, from, pilot.pose))
			if not engine.in_cabin(pilot.location(), pilot.point(CampusData.rooms())) and pilot.location() != "lift_" + host: lift_owners.erase(host)
		else: engine.step(dt, "", {})
		lifts.lifts[host] = engine.lifts[host]
	for a: CooperativeActor in sim.active_actors():
		var view := a.feature(&"campus.elevator") as ElevatorModule
		view.lifts = lifts.lifts
		view.ride = _lift_for(a).ride if a.location() == "lift_" + _lift_host(a) or _lift_for(a).in_cabin(a.location(), a.point(CampusData.rooms())) else {}


func _start_car(a: CooperativeActor) -> void:
	var garage := a.feature(&"garage.world") as GarageModule
	if garage.car_used or a.fate().over(): return
	driver = a.id
	passengers = [a.id]
	_enter_vehicle(a)
	garage_jobs.clear()
	garage.start_chase(true)
	a.event("notice", {"text": "车已启动。车开走前，附近队友可以自行上车。"})
	sim.checkpoint_requested.emit()


func _enter_vehicle(a: CooperativeActor) -> void:
	cancel_actor_jobs(a)
	a.travel(a.location(), a.pose)
	a.vehicle = true
	a.event("drive", {"driver": driver, "scene": a.scene_version})


func _disembark() -> Array:
	var occupants := passengers.duplicate()
	passengers.clear()
	driver = ""
	for id: String in occupants:
		var a := sim.actor(id)
		a.vehicle = false
		a.travel(a.location(), a.pose)
	return occupants


func _garage_tick(dt: float) -> void:
	var a := _owner("garage")
	if a == null: return
	var garage := a.feature(&"garage.world") as GarageModule
	if not driver.is_empty() and sim.actors.has(driver) and garage.driving():
		a = sim.actor(driver)
		prepare(a)
		var online := bool(sim.room.members[driver]["connected"])
		var axis := Vector2(a.input["x"], a.input["y"]) if online else Vector2.DOWN
		garage.chase_step(dt, CarChaseRules.controls(axis))
		for e: Dictionary in garage.take_events():
			if e["kind"] == "kill":
				garage.cancel_chase()
				for id: String in _disembark(): apply_event(sim.actor(id), "garage", e)
				sim.checkpoint_requested.emit()
			elif e["kind"] == "ending":
				for id: String in _disembark(): finish_route(sim.actor(id), "car")
			elif e["kind"] != "drive": apply_event(a, "garage", e)
	for id: String in garage_jobs.keys():
		if not sim.is_participating(id) or sim.actor(id).fate().over():
			garage_jobs.erase(id)
			continue
		var worker := sim.actor(id)
		prepare(worker)
		garage.job = garage_jobs[id]
		garage._job_tick(dt)
		if garage.job == null: garage_jobs.erase(id)
		else: garage_jobs[id] = garage.job
		garage.job = null
		drain(worker, "garage")
	var people: Array = sim.active_actors().filter(func(p: CooperativeActor) -> bool: return p.location() == GarageModule.ROOM and not p.fate().over() and not p.vehicle)
	if people.is_empty():
		garage.roam["on"] = false
		return
	var observers: Array = []
	var nearest := INF
	var shadow := Vector2(float(garage.roam["x"]), float(garage.roam["y"]))
	for other: CooperativeActor in people:
		if other.talent().has("drive") and garage.car_right.is_empty():
			garage.car_right_cell()
		var at := other.point(CampusData.rooms())
		observers.append({"x": at.x, "y": at.y, "ang": CampusGeometry.ang_from_yaw(float(other.pose["yaw"])),
			"pitch": other.pose["pitch"], "eye_y": float(other.pose["position"][1]) + 1.65, "torch": other.bag().torch_on})
		var distance := at.distance_squared_to(shadow)
		if distance < nearest:
			nearest = distance
			a = other
	var context := prepare(a).duplicate()
	context["observers"] = observers
	context["coop_pressure"] = true
	garage.set_context(context)
	garage.tick(dt) # One monster clock, independent of the number of observers.
	drain(a, "garage")
	if not garage.roam_visible(): return
	var illuminated := garage.lit()
	shadow = Vector2(float(garage.roam["x"]), float(garage.roam["y"]))
	for other: CooperativeActor in people:
		var distance := other.point(CampusData.rooms()).distance_to(shadow)
		if distance < 150.0: other.school().change_san(-1.1 * dt * float(CooperativeContext.base(other)["drain_mul"]), 0.0)
		if distance < GarageModule.REACH and not illuminated and float(garage.roam["litAcc"]) < GarageModule.LIT_NEED * 0.5 and other.enter_cool <= 0:
			kill(other, "你在黑暗里撞上了车道里的黑影。", "grip", "garage")


func _broadcast_tick(dt: float) -> void:
	var a := _owner("broadcast")
	if a == null: return
	var radio := a.feature(&"story.broadcast") as BroadcastModule
	if not _radio_job.is_empty() and sim.actors.has(_radio_job["owner"]):
		var worker := sim.actor(_radio_job["owner"])
		var before: Array = _radio_job["pose"]["position"]
		var now: Array = worker.pose["position"]
		if worker.location() != _radio_job["world"] or Vector3(before[0], before[1], before[2]).distance_to(Vector3(now[0], now[1], now[2])) > 0.55:
			_radio_job.clear()
		else:
			_radio_job["left"] = float(_radio_job["left"]) - dt
			if _radio_job["left"] <= 0:
				prepare(worker)
				radio.job_done(int(_radio_job["index"]))
				drain(worker, "broadcast")
				_radio_job.clear()
	prepare(a)
	radio.tick(dt)
	drain(a, "broadcast")
	if radio.b["phase"] == "bell":
		for other: CooperativeActor in sim.active_actors():
			if other.fate().over() or other.vehicle: continue
			prepare(other)
			radio.try_exit(false)
			drain(other, "broadcast")


func _exchange_tick(dt: float) -> void:
	var a := _owner("exchange")
	if a == null: return
	prepare(a)
	var visit := a.feature(&"story.exchange") as ExchangeModule
	if visit.s["phase"] != "escort":
		visit.tick(dt)
		drain(a, "exchange")
		return
	var advance := false
	var near := false
	var danger: CooperativeActor
	var nearest := INF
	for id: String in sim.room.alive_ids():
		var p := sim.actor(id)
		prepare(p)
		var distance := visit.tail_dist()
		if distance <= ExchangeModule.WARN:
			_escort_lag[id] = 0.0
			if _escort_lost.erase(id): p.event("notice", {"text": "我重新跟上了接待队伍。"})
			advance = advance or not _escort_lost.get(id, false)
			near = near or distance <= ExchangeModule.FOLLOW
		else:
			_escort_lag[id] = float(_escort_lag.get(id, 0)) + dt
			if float(_escort_lag[id]) >= ExchangeModule.GRACE and not _escort_lost.get(id, false):
				_escort_lost[id] = true
				p.event("notice", {"text": "我掉队了。队友的接待任务仍在继续。"})
		if p.location() == "out" and distance > ExchangeModule.FOLLOW:
			for hunter: Dictionary in visit.s["search"]:
				var hp := Vector2(float(hunter["x"]), float(hunter["y"]))
				var dist := hp.distance_to(p.point(CampusData.rooms())) * CampusGeometry.U2M
				if dist <= ExchangeModule.SEE_RANGE and dist < nearest and sim.patrol.main.nav.los(PatrolNav.point("out", hp.x, hp.y), PatrolNav.point("out", p.point(CampusData.rooms()).x, p.point(CampusData.rooms()).y)):
					danger = p
					nearest = dist
	if advance: visit.s["prog"] = minf(float(visit._route()["len"]), float(visit.s["prog"]) + ExchangeModule.LEAD * 21.0 * dt * (1.0 if near else ExchangeModule.SLOW))
	if danger != null:
		prepare(danger)
		visit._search_tick(dt, false)
		drain(danger, "exchange")
	else:
		prepare(a)
		visit._search_tick(dt, true)
	if float(visit.s["prog"]) >= float(visit._route()["len"]):
		for id: String in sim.room.alive_ids():
			if _escort_lost.get(id, false) or sim.actor(id).vehicle: continue
			prepare(sim.actor(id))
			if visit.tail_dist() <= ExchangeModule.FOLLOW:
				finish_route(sim.actor(id), "international")


func _anomaly_tick(dt: float) -> void:
	var alive := sim.room.alive_ids().filter(func(id: String) -> bool: return not sim.actor(id).fate().over())
	if alive.is_empty(): return
	if anomaly_owner not in alive:
		var previous := sim.actor(anomaly_owner) if sim.actors.has(anomaly_owner) else null
		var continuing := alive.filter(func(id: String) -> bool: return id in anomaly_participants and (sim.actor(id).feature(&"anomaly.world") as AnomalyModule).is_active())
		anomaly_owner = String(continuing[0] if not continuing.is_empty() else alive[anomaly_round % alive.size()])
		if continuing.is_empty() and previous != null:
			var old_effect := previous.feature(&"anomaly.world") as AnomalyModule
			prepare(previous)
			old_effect.end_now()
			old_effect.take_events() # An expired personal event cannot punish its successor.
			_copy_anomaly_schedule(old_effect, sim.actor(anomaly_owner).feature(&"anomaly.world") as AnomalyModule)
			anomaly_participants.clear()
	var a := sim.actor(anomaly_owner)
	var ctx := prepare(a)
	var weird := a.feature(&"anomaly.world") as AnomalyModule
	# The room shares one anomaly clock. Any exposed backpack can quicken it once.
	ctx["exposed_pack"] = alive.any(func(id: String) -> bool:
		return sim.room.members[id]["connected"] and sim.actor(id).school().pack_exposed())
	weird.set_context(ctx)
	var was := weird.is_active()
	weird.tick(dt)
	if not was and weird.is_active():
		anomaly_participants = [a.id]
		if weird.active_id() in ["rain", "blackout", "moth", "exercise"]:
			for id: String in alive:
				if id == a.id: continue
				var other := sim.actor(id)
				if weird.active_id() in ["rain", "blackout"] or other.location() == a.location():
					_copy_anomaly_schedule(weird, other.feature(&"anomaly.world") as AnomalyModule)
					anomaly_participants.append(id)
	drain(a, "anomaly")
	var cycle := weird.rain_cycle()
	if cycle >= 0:
		for id: String in alive:
			if not sim.room.members[id]["connected"]: continue
			var listener := sim.actor(id)
			var omen := (listener.feature(&"anomaly.world") as AnomalyModule).hear_rain(cycle, listener.location(), weird.is_active())
			if not omen.is_empty(): listener.event("notice", {"text": omen})
	for id: String in anomaly_participants:
		if id == a.id or id not in alive: continue
		var other := sim.actor(id)
		prepare(other)
		var effect := other.feature(&"anomaly.world") as AnomalyModule
		if effect.is_active(): effect.tick(dt)
		drain(other, "anomaly")
	if was and not weird.is_active():
		# Protection can end one member's exposure before the shared event expires.
		var continuing := alive.filter(func(id: String) -> bool: return id in anomaly_participants and (sim.actor(id).feature(&"anomaly.world") as AnomalyModule).is_active())
		if not continuing.is_empty():
			anomaly_owner = String(continuing[0])
		else:
			anomaly_participants.clear()
			anomaly_round += 1
			anomaly_owner = String(alive[anomaly_round % alive.size()])
			_copy_anomaly_schedule(weird, sim.actor(anomaly_owner).feature(&"anomaly.world") as AnomalyModule)


func _copy_anomaly_schedule(source: AnomalyModule, target: AnomalyModule) -> void:
	if source == target: return
	# Only the shared event/scheduler moves. Personal cola debt, clues and traces stay
	# with their owner; copying the module save would silently transfer those too.
	target.an = source.an.duplicate(true)
	if not target.is_active(): target.an["data"] = {}
	target.hist = source.hist.duplicate()
	target.seen = source.seen.duplicate()
	target._rng.seed = source._rng.seed
	target._rng.state = source._rng.state
	target.pre_told = false


func capture() -> Dictionary:
	var pending := {}
	for key: StringName in sim.shared:
		var m: FeatureModule = sim.shared[key]
		if "_pending" in m: pending[String(key)] = m.get("_pending")
	var engines := {}
	for host: String in lift_engines: engines[host] = lift_engines[host].capture()
	var radio: BroadcastModule = sim.shared[&"story.broadcast"]
	var extra := {"garage_jobs": garage_jobs, "offer_sequence": _offer_sequence, "radio": {"held": radio.held, "progress": radio.progress, "origin": radio.origin}, "garage_job": (sim.shared[&"garage.world"] as GarageModule).job, "cyber_unlocked": cyber_unlocked, "escort_lag": _escort_lag, "escort_lost": _escort_lost}
	return {"lifts": lifts.capture(), "lift_engines": engines, "lift_owners": lift_owners.duplicate(), "lift_riders": lift_riders.duplicate(true), "driver": driver, "passengers": passengers.duplicate(), "anomaly_owner": anomaly_owner, "anomaly_round": anomaly_round, "anomaly_participants": anomaly_participants.duplicate(), "termination_owner": termination_owner, "radio_job": _radio_job.duplicate(true), "pending": pending.duplicate(true), "extra": extra.duplicate(true)}


func restore(data: Dictionary) -> void:
	lifts.restore(data["lifts"])
	for host: String in lift_engines:
		lift_engines[host].restore(data["lift_engines"][host])
		lifts.lifts[host] = lift_engines[host].lifts[host]
	lift_owners = data["lift_owners"].duplicate()
	lift_riders = data["lift_riders"].duplicate(true)
	driver = String(data["driver"])
	passengers = data["passengers"].duplicate()
	anomaly_owner = String(data["anomaly_owner"])
	anomaly_round = int(data["anomaly_round"])
	anomaly_participants = data["anomaly_participants"].duplicate()
	termination_owner = String(data["termination_owner"])
	_radio_job = data["radio_job"].duplicate(true)
	var extra: Dictionary = data["extra"]
	_offer_sequence = int(extra.get("offer_sequence", 0))
	garage_jobs = extra.get("garage_jobs", {}).duplicate(true)
	var radio: BroadcastModule = sim.shared[&"story.broadcast"]
	radio.held = bool(extra["radio"]["held"])
	radio.progress = float(extra["radio"]["progress"])
	radio.origin = extra["radio"]["origin"]
	(sim.shared[&"garage.world"] as GarageModule).job = null
	if garage_jobs.is_empty() and extra["garage_job"] != null:
		var owner := sim.lease_owner("garage")
		if sim.is_participating(owner): garage_jobs[owner] = extra["garage_job"]
	var garage := sim.shared[&"garage.world"] as GarageModule
	passengers = passengers.filter(func(id: String) -> bool: return sim.is_participating(id))
	if not driver.is_empty() and driver not in passengers:
		driver = String(passengers.front()) if not passengers.is_empty() else ""
		if driver.is_empty(): garage.cancel_chase()
	if not garage.driving() and not passengers.is_empty():
		# Old saves could be frozen on a car vote after the chase had already ended.
		garage.cancel_chase()
		_disembark()
	cyber_unlocked = bool(extra.get("cyber_unlocked", extra.get("qualified", {}).get("route") == "cyber"))
	_escort_lag = extra["escort_lag"].duplicate()
	_escort_lost = extra["escort_lost"].duplicate()
	for key: String in data["pending"]:
		if sim.shared.has(StringName(key)): sim.shared[StringName(key)].set("_pending", data["pending"][key])
