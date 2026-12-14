class_name DrivingIncidents
extends RefCounted
## Vehicle incident times are active driving seconds. The saved clock and draw
## index make checkpoint loads and authority handoffs independent of frame rate.

const CABIN := ["windscreen", "rear_tap", "rear_breath"]
const ROAD := ["obstruction", "crossing", "rough", "detour", "skid", "oncoming"]
const LANE_HAZARDS := ["obstruction", "detour", "oncoming"]
const REPLY_SECONDS := 4.0
const ROAD_WARNING := 4.5
const ROAD_COOLDOWN := 8.0
# A full stop slightly early still yields. Never require creeping up to a single line.
const YIELD_ZONE := 18.0

static func create(seed_value: int, nightmare: bool) -> Dictionary:
	return {"seed": seed_value, "nightmare": nightmare, "time": 0.0, "draw": 0,
		"cabin_due": 18.0, "bump_due": 25.0, "road_due": 15.0, "cool_until": 0.0, "active": {}}


static func valid(s: Dictionary) -> bool:
	if not s.get("seed") is int and not SaveSchema.is_integer(s.get("seed"), -2147483648, 2147483647):
		return false
	if not s.get("nightmare") is bool or not SaveSchema.is_integer(s.get("draw"), 0, 2147483647):
		return false
	for key: String in ["time", "cabin_due", "bump_due", "road_due", "cool_until"]:
		if not SaveSchema.number_in(s.get(key), 0.0, 86400.0): return false
	if not s.get("active") is Dictionary: return false
	var e: Dictionary = s["active"]
	if e.is_empty(): return true
	return e.get("kind") in CABIN + ROAD + ["bump"] and SaveSchema.is_integer(e.get("id"), 0, 2147483647) \
		and SaveSchema.number_in(e.get("remaining"), 0.0, 6.0) and SaveSchema.number_in(e.get("duration"), 0.0, 6.0) \
		and SaveSchema.number_in(e.get("at"), 0.0, 2000.0) and SaveSchema.is_integer(e.get("blocked"), -1, 1) \
		and e.get("crossing") is bool


static func minimum_room(d: Dictionary) -> float:
	var s := float(d["distance"])
	var next_fork := int(d["nextFork"])
	var stop := CarChaseRules.length_m(d) - 10.0
	if int(d["branch"]) != 0: return 0.0
	if next_fork > 0 and s < float(CarChaseRules.forks(d)[next_fork - 1][0]) + CarChaseRules.FORK_END:
		return 0.0
	if next_fork < CarChaseRules.forks(d).size():
		stop = minf(stop, float(CarChaseRules.forks(d)[next_fork][0]) - CarChaseRules.FORK_START)
	if d.has("route"):
		for section: Array in d.route.sections:
			if section[0] not in ["circle","crossing"]: continue
			if s < float(section[1]) + 27: stop = minf(stop,float(section[1])-75)
	var obstacle := int(d["nextObstacle"])
	if obstacle < CarChaseRules.obstacles(d).size():
		stop = minf(stop, float(CarChaseRules.obstacles(d)[obstacle][0]) - 9.0)
	return stop - s


static func _draw(s: Dictionary) -> RandomNumberGenerator:
	s["draw"] = int(s["draw"]) + 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(s["seed"]), int(s["draw"])])
	return rng


static func start(s: Dictionary, d: Dictionary, kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var gap := minimum_room(d)
	var duration := REPLY_SECONDS if kind == "rear_breath" else 1.7 if kind == "windscreen" else 1.1
	var distance := float(d["distance"])
	if kind in LANE_HAZARDS:
		duration = ROAD_WARNING
		distance += clampf(float(d["speed"]) * ROAD_WARNING, 32.0, gap - 3.0)
	elif kind == "crossing":
		duration = rng.randf_range(3.0, 6.0)
		distance += clampf(float(d["speed"]) * 3.0, 27.0, gap - 3.0)
	elif kind == "bump":
		duration = 1.25
		distance += clampf(float(d["speed"]), 10.0, gap - 3.0)
	elif kind in ["rough", "skid"]:
		duration = rng.randf_range(2.0, 3.0)
	var event := {"id": int(s["draw"]), "kind": kind, "remaining": duration, "duration": duration,
		"at": clampf(distance, 0.0, CarChaseRules.length_m(d)), "blocked": -1 if rng.randf() < 0.5 else 1,
		"crossing": false}
	s["active"] = event
	return {"type": "incident", "incident": kind}


static func advance(s: Dictionary, d: Dictionary, input: Dictionary, dt: float, events: Array) -> Dictionary:
	s["time"] = float(s["time"]) + dt
	var now := float(s["time"])
	for entry: Array in [["road_due", 15.0], ["cabin_due", 18.0], ["bump_due", 25.0]]:
		var key: String = entry[0]
		if now < float(s[key]): continue
		s[key] = now + float(entry[1])
		if now < float(s["cool_until"]) or not s["active"].is_empty(): continue
		var gap := minimum_room(d)
		var nightmare := bool(s["nightmare"])
		if key == "road_due" and (not nightmare or gap < 35.0 or float(d["speed"]) < 6.0): continue
		if key == "bump_due" and (gap < 14.0 or float(d["speed"]) < 6.0): continue
		if key == "cabin_due" and (gap < 30 or int(d["branch"]) != 0 or float(d["distance"]) >= CarChaseRules.length_m(d) - 25.0): continue
		var rng := _draw(s)
		var probability := 0.60 if key == "road_due" else (0.30 if key == "bump_due" else (0.45 if nightmare else 0.35))
		if rng.randf() >= probability: continue
		var choices: Array = ROAD if key == "road_due" else (CABIN if key == "cabin_due" else ["bump"])
		events.append(start(s, d, choices[rng.randi_range(0, choices.size() - 1)], rng))

	var e: Dictionary = s["active"]
	if e.is_empty(): return {}
	var kind := String(e["kind"])
	var before := float(e["at"]) - float(d["distance"])
	if kind == "crossing":
		if before <= YIELD_ZONE and float(d["speed"]) <= 2.0 and float(input.get("braking", 0.0)) >= 0.25:
			e["crossing"] = true
		if e["crossing"]:
			e["remaining"] = maxf(0.0, float(e["remaining"]) - dt)
			if float(e["remaining"]) <= 0.0:
				_finish(s, false)
				events.append({"type": "crossed"})
				return {}
		# The road constraint prevents hitting a pedestrian while the waiting prompt is shown.
		return {"speed_limit": 0.0 if e["crossing"] else sqrt(maxf(0.0, (before - 5.0) * 12.0)), "hold_pursuit": true}

	if kind == "bump" and before > 0.0: return {}
	if kind in LANE_HAZARDS and float(e["remaining"]) <= 0.0: return {}
	e["remaining"] = maxf(0.0, float(e["remaining"]) - dt)
	if kind in LANE_HAZARDS:
		if float(e["remaining"]) > 0.0:
			# A deliberate approach limit gives even a late spawn its full warning time.
			return {"speed_limit": maxf(2.0, (before - 1.0) / maxf(0.05, float(e["remaining"]) + dt)), "hold_pursuit": true}
		return {}
	if kind == "bump" and float(e["remaining"]) + dt >= float(e["duration"]):
		events.append({"type": "bump_contact"})
	if float(e["remaining"]) <= 0.0:
		if kind == "rear_breath": events.append({"type": "reply_missed"})
		_finish(s, kind in CABIN)
		return {}
	return {"grip": 0.56} if kind == "skid" else {}


static func contacts(s: Dictionary, d: Dictionary) -> bool:
	var e: Dictionary = s["active"]
	if e.get("kind") not in LANE_HAZARDS or float(e["remaining"]) > 0.0 or float(d["distance"]) < float(e["at"]):
		return false
	var hit := float(d["x"]) * int(e["blocked"]) >= -0.5
	_finish(s, false)
	return hit


static func reply(s: Dictionary, id: int) -> bool:
	var e: Dictionary = s.get("active", {})
	if e.get("kind") != "rear_breath" or int(e.get("id", -1)) != id or float(e["remaining"]) <= 0.0: return false
	_finish(s, true)
	return true


static func _finish(s: Dictionary, in_cabin: bool) -> void:
	s["active"] = {}
	var wait := (16.0 if s["nightmare"] else 20.0) if in_cabin else ROAD_COOLDOWN
	s["cool_until"] = float(s["time"]) + wait


static func prompt(e: Dictionary, car: Dictionary = {}) -> String:
	match e.get("kind"):
		"rear_breath": return "后座有人贴近耳边。应答（E） · %.1f 秒" % float(e["remaining"])
		"obstruction", "detour", "oncoming":
			var title := {"obstruction": "前方有障碍", "detour": "前方施工", "oncoming": "对面有车开过来"}
			return "%s · 向%s变道" % [title[e["kind"]], "右" if int(e["blocked"]) < 0 else "左"]
		"crossing":
			if e["crossing"]: return "等同学走过 · %.1f 秒" % float(e["remaining"])
			if not car.is_empty():
				var gap := float(e["at"]) - float(car["distance"])
				if gap > YIELD_ZONE and float(car["speed"]) <= 2.0:
					return "距白线 %d 米 · 缓慢靠近后刹车" % ceili(gap)
			return "行人横穿 · 请刹车，停在白线前"
		"rough": return "路面不平"
		"skid": return "路面湿滑 · 放缓转向"
		"bump": return "前方减速带"
	return ""
