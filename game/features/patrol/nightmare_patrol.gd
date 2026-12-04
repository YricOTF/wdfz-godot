class_name NightmarePatrol
extends RefCounted
## Dream difficulty decisions and navigation. The content adapter supplies tuning and campus frames.
## Saving PCG seeds/states as decimal strings preserves all 64 bits through JSON.
var cadence := 5.0
var unseen_delay := 1.0
var horizontal_margin := 10.0
var teleport_chance := 0.05
var ability_chance := 0.10
var transfer_chance := 0.0
var ability_duration := 20.0
var teleport_cooldown := 30.0
var chase_min_metres := 50.0
var chase_tolerance_metres := 2.0
var haste_enabled := true
var quiet_enabled := true
var memory_enabled := true
var intercept_enabled := true

const ABILITIES := ["haste", "quiet", "memory", "intercept"]
const TRANSFER_MIN_METRES := 50.0
const TRANSFER_COOLDOWN := 60.0
const SELF := "self"


static func fresh() -> Dictionary:
	return {"seed": "", "rng": "0", "sequence": 0, "unseen": 0.0, "elapsed": 0.0,
		"ability": "", "remaining": 0.0, "breath": 0.0, "cooldown": 0.0, "blinks": 0,
		"sightings": {}, "transfer_cooldowns": {}, "transferred": ""}


static func valid(s: Variant) -> bool:
	if not s is Dictionary: return false
	if not s.get("seed") is String or (s["seed"] != "" and not String(s["seed"]).is_valid_int()): return false
	if not s.get("rng") is String or not String(s["rng"]).is_valid_int(): return false
	if not SaveSchema.is_integer(s.get("sequence"), 0, 2147483647) or not SaveSchema.is_integer(s.get("blinks"), 0, 2147483647): return false
	for key: String in ["unseen", "elapsed", "remaining", "breath", "cooldown"]:
		if not SaveSchema.number_in(s.get(key), 0.0, 86400.0): return false
	if not s.get("transferred", "") is String: return false
	var sightings: Variant = s.get("sightings", {})
	var cooldowns: Variant = s.get("transfer_cooldowns", {})
	if not sightings is Dictionary or not cooldowns is Dictionary or sightings.size() > 4 or cooldowns.size() > 4: return false
	for id: Variant in sightings:
		if not id is String or not PatrolSearch.valid_point(sightings[id]): return false
	for id: Variant in cooldowns:
		if not id is String or not SaveSchema.number_in(cooldowns[id], 0.0, TRANSFER_COOLDOWN): return false
	return s.get("ability") == "" or s.get("ability") in ABILITIES


func enabled() -> Array[String]:
	var pool: Array[String] = []
	if haste_enabled: pool.append("haste")
	if quiet_enabled: pool.append("quiet")
	if memory_enabled: pool.append("memory")
	if intercept_enabled: pool.append("intercept")
	return pool


## Solo runs encode their 32-bit seed in base 36 on the phone module. Hosts already have it
## as an integer. Older handcrafted run IDs keep a deterministic fallback.
static func seed_number(value: Variant) -> int:
	if value is int or value is float: return int(value)
	var raw := String(value)
	var result := 0
	if raw.length() > 0 and raw.length() <= 7:
		for i in raw.length():
			var digit := "0123456789abcdefghijklmnopqrstuvwxyz".find(raw.substr(i, 1))
			if digit < 0: return CampusTerminal.fnv(raw)
			result = result * 36 + digit
		return result
	return CampusTerminal.fnv(raw)


func draw(s: Dictionary, run_seed: Variant) -> String:
	if s["seed"] == "": s["seed"] = str(seed_number(run_seed))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s["seed"]) + int(s["sequence"])
	var roll := rng.randf()
	var outcome := ""
	if roll < teleport_chance:
		outcome = "teleport"
	elif roll < teleport_chance + transfer_chance:
		outcome = "transfer"
	elif roll < teleport_chance + transfer_chance + ability_chance:
		var pool := enabled()
		if not pool.is_empty(): outcome = pool[rng.randi_range(0, pool.size() - 1)]
	s["rng"] = str(rng.state)
	s["sequence"] = int(s["sequence"]) + 1
	return outcome


static func suspend(s: Dictionary) -> void:
	s["unseen"] = 0.0
	s["ability"] = ""
	s["remaining"] = 0.0
	s["breath"] = 0.0


## A protected interval freezes the cadence. Losing sight of the patrol starts a fresh continuous
## observation window. An occupied ability slot consumes its roll without replacing the active one.
func advance(s: Dictionary, dt: float, run_seed: Variant, hidden: bool, paused: bool) -> String:
	s["cooldown"] = maxf(0.0, float(s["cooldown"]) - dt)
	var cooldowns: Dictionary = s["transfer_cooldowns"]
	for id: String in cooldowns.keys():
		var left := float(cooldowns[id]) - dt
		if left <= 1e-7: cooldowns.erase(id)
		else: cooldowns[id] = left
	if paused or not hidden:
		suspend(s)
		if not paused: s["elapsed"] = 0.0
		return ""
	var before := float(s["unseen"])
	s["unseen"] = minf(unseen_delay, before + dt)
	var eligible_dt := maxf(0.0, dt - (float(s["unseen"]) - before))
	if eligible_dt <= 0.0: return ""
	var cue := ""
	if s["ability"] != "":
		s["remaining"] = maxf(0.0, float(s["remaining"]) - eligible_dt)
		if float(s["remaining"]) <= 1e-7 or s["ability"] not in enabled():
			s["ability"] = ""
		elif s["ability"] == "quiet":
			s["breath"] = float(s["breath"]) - eligible_dt
			if float(s["breath"]) <= 1e-7:
				s["breath"] = 6.0
				cue = "breath"
	s["elapsed"] = float(s["elapsed"]) + eligible_dt
	if float(s["elapsed"]) + 1e-7 < cadence: return cue
	s["elapsed"] = maxf(0.0, float(s["elapsed"]) - cadence)
	var outcome := draw(s, run_seed)
	if outcome == "teleport":
		return outcome if float(s["cooldown"]) <= 0.0 else cue
	if outcome == "transfer": return outcome
	if outcome != "" and s["ability"] == "":
		s["ability"] = outcome
		s["remaining"] = ability_duration
		s["breath"] = 6.0
		return outcome
	return cue


static func choose_member(s: Dictionary, candidates: Array[String]) -> String:
	if candidates.is_empty(): return ""
	var rng := RandomNumberGenerator.new()
	rng.state = int(s["rng"])
	var id := candidates[rng.randi_range(0, candidates.size() - 1)]
	s["rng"] = str(rng.state)
	return id


static func special(scene: String) -> bool:
	return scene in CampusSpace.SEPARATE or scene.begins_with("lift_")


static func xy(p: Dictionary) -> Vector2:
	return Vector2(float(p["x"]), float(p["y"]))


var _space: CampusSpace


func _init(space: CampusSpace = null) -> void:
	_space = space


func _level(p: Dictionary) -> float:
	var scene := String(p["scene"])
	if special(scene) or scene == "bell1" or not _space.contains(scene): return INF
	return _space.frame(scene).origin.y + float(p["fy"])


## The authored graph bakes each walk edge as its navigable path length / patrol speed.
## Door and bridge transition costs use these same units in PatrolNav.approach. Only the
## moving target/landing endpoints need fresh grid queries for each decision.
func _approaches(nav: PatrolNav, target: Dictionary, scene: String) -> Array:
	if scene == target["scene"]: return [{"point":target, "cost":0.0, "first":Vector2.ZERO}]
	if _space == null or not _space.contains(scene) or not _space.contains(target["scene"]): return []
	var level := _level(target)
	if not is_finite(level): return []
	var pending: Dictionary = {}
	var routes: Dictionary = {}
	for id: String in nav.nodes:
		var point: Dictionary = nav.nodes[id]
		if point["scene"] != target["scene"] or absf(_level(point) - level) > 0.3: continue
		var leg := _walk_metric(nav, target, point)
		var cost := float(leg["distance"])
		if not is_finite(cost): continue
		var first: Vector2 = leg["first"]
		routes[id] = {"point":point, "cost":cost, "first":first}
		pending[id] = cost
	var anchors: Array = []
	while not pending.is_empty():
		var start := ""
		var cheapest := INF
		for key: String in pending:
			if float(pending[key]) < cheapest:
				cheapest = float(pending[key])
				start = key
		pending.erase(start)
		var route: Dictionary = routes[start]
		if route["point"]["scene"] == scene:
			anchors.append(route)
			continue
		for link: Dictionary in nav._adj.get(start, []):
			var id := String(link["to"])
			var q: Dictionary = nav.nodes[id]
			if absf(_level(q) - level) > 0.3: continue
			var cost := cheapest + float(link["weight"]) * nav.speed
			if not is_finite(cost) or (routes.has(id) and float(routes[id]["cost"]) <= cost): continue
			routes[id] = {"point":q, "cost":cost, "first":route["first"]}
			pending[id] = cost
	return anchors


## Identical octile length to PatrolNav.length(nav.path(a,b)) for ordinary uniform grids.
## Read the native A* cells directly instead of allocating world-point dictionaries for every
## intermediate step of every candidate. Only the first direction and scalar length are needed.
func _walk_metric(nav: PatrolNav, a: Dictionary, b: Dictionary) -> Dictionary:
	var missing := {"distance":INF, "first":Vector2.ZERO}
	var id := String(a["scene"])
	if id != b["scene"] or special(id) or id == "bell1" or nav.is_stairwell(id): return missing
	var grid := nav.grid(id)
	if grid.is_empty(): return missing
	var start := nav.snap(id, a)
	var end := nav.snap(id, b)
	if start.is_empty() or end.is_empty(): return missing
	var cells := nav._astar(id).get_id_path(nav.cell(id, start), nav.cell(id, end))
	if cells.is_empty(): return missing
	var diagonal := 0
	for i in range(1, cells.size()):
		if cells[i].x != cells[i - 1].x and cells[i].y != cells[i - 1].y: diagonal += 1
	var first := cells[mini(1, cells.size() - 1)]
	return {"distance":float(grid["step"]) * (cells.size() - 1 + diagonal * (sqrt(2.0) - 1.0)),
		"first": (xy(nav.cell_world(id, first.x, first.y)) - xy(a)).normalized()}


func _metric(nav: PatrolNav, anchors: Array, q: Dictionary) -> Dictionary:
	var best := {"distance":INF, "first":Vector2.ZERO}
	for entry: Dictionary in anchors:
		var p: Dictionary = entry["point"]
		var leg := _walk_metric(nav, p, q)
		var distance := float(entry["cost"]) + float(leg["distance"])
		if distance < float(best["distance"]):
			var first: Vector2 = entry["first"]
			if first.length_squared() < 0.001: first = leg["first"]
			best = {"distance":distance, "first":first}
	return best


func _in_scene(p: Dictionary, scene: String) -> Vector2:
	if scene == p["scene"]: return xy(p)
	var sample := CampusGeometry.to_scene(_space.rooms.get(p["scene"]), xy(p))
	var world := _space.frame(p["scene"]) * Vector3(sample.x, float(p["fy"]), sample.y)
	var local := _space.frame(scene).affine_inverse() * world
	return CampusGeometry.to_world(_space.rooms.get(scene), local.x, local.z)


## Candidate and current route lengths are measured on the same walkable surface. Never guess a
## straight-line distance through a wall, an unconnected floor or a private instance.
func valid_chase_destination(nav: PatrolNav, origin: Dictionary, goal: Dictionary, q: Dictionary, old_length: float,
		move: Vector2, exclusions: Array, hidden: Callable, anchors: Array = []) -> bool:
	var scene := String(origin["scene"])
	if special(scene) or nav.is_stairwell(scene) or scene == "bell1" or nav.grid(scene).is_empty(): return false
	if scene != q["scene"] or absf(float(q["fy"]) - float(origin["fy"])) > 0.1: return false
	if scene == goal["scene"] and absf(float(goal["fy"]) - float(q["fy"])) > 0.1: return false
	if not is_finite(old_length) or old_length * CampusGeometry.U2M < chase_min_metres: return false
	var cell := nav.cell(scene, q)
	if not nav.is_free(scene, cell.x, cell.y) or xy(q).distance_to(xy(origin)) < 3.0 / CampusGeometry.U2M: return false
	for forbidden: Vector2 in exclusions:
		if forbidden.distance_to(xy(q)) < 10.0 / CampusGeometry.U2M: return false
	# Keep the approaches to all doors clear, including the sole door of an interior room.
	for exit_point: Vector2 in places(nav, scene)["exits"]:
		if exit_point.distance_to(xy(q)) < 2.0 / CampusGeometry.U2M: return false
	if anchors.is_empty(): anchors = _approaches(nav, goal, scene)
	var metric := _metric(nav, anchors, q)
	var distance := float(metric["distance"])
	if not is_finite(distance) or distance < old_length or (distance - old_length) * CampusGeometry.U2M > chase_tolerance_metres: return false
	if distance * CampusGeometry.U2M <= 60.0 and move.length_squared() > 0.001:
		var heading := (_in_scene(q, goal["scene"]) - xy(goal)).normalized()
		var first: Vector2 = metric["first"]
		if maxf(heading.dot(move.normalized()), first.dot(move.normalized())) >= cos(deg_to_rad(30.0)): return false
	return hidden.is_valid() and bool(hidden.call(q))


func chase_destination(nav: PatrolNav, origin: Dictionary, goal: Dictionary, move: Vector2, exclusions: Array, hidden: Callable, rng_state: int) -> Dictionary:
	var scene := String(origin["scene"])
	if special(scene) or special(goal["scene"]) or nav.is_stairwell(scene) or scene == "bell1" or nav.grid(scene).is_empty(): return {}
	var anchors := _approaches(nav, goal, scene)
	if anchors.is_empty(): return {}
	var old_length := float(_metric(nav, anchors, origin)["distance"])
	if not is_finite(old_length) or old_length * CampusGeometry.U2M < chase_min_metres: return {}
	var rng := RandomNumberGenerator.new()
	rng.state = rng_state
	var center := _in_scene(goal, scene)
	var radius := xy(origin).distance_to(center)
	var angle := rng.randf_range(0.0, TAU)
	# Constant work per decision, independent of map size. Most candidates fail the cheap guards.
	for i in 24:
		var offset := Vector2.from_angle(angle + i * TAU / 24.0) * (radius + rng.randf_range(0.0, chase_tolerance_metres / CampusGeometry.U2M))
		var at := center + offset
		var q := PatrolNav.point(scene, at.x, at.y, float(origin["fy"]))
		var cell := nav.cell(scene, q)
		if not nav.is_free(scene, cell.x, cell.y): continue
		q = nav.cell_world(scene, cell.x, cell.y)
		q["fy"] = origin["fy"]
		if valid_chase_destination(nav, origin, goal, q, old_length, move, exclusions, hidden, anchors): return q
	return {}


var _places: Dictionary = {}


## Only genuine doorways, stairs and cross-region links count as exits. The navigation graph
## also contains internal route stops which must never become interception targets.
func places(nav: PatrolNav, scene: String) -> Dictionary:
	if _places.has(scene): return _places[scene]
	var forbidden: Array = []
	var exits: Array = []
	var room: Dictionary = nav._rooms.get(scene, {})
	for row in room.get("grid", []).size():
		var tiles := String(room["grid"][row])
		var col := tiles.find("H")
		while col >= 0:
			forbidden.append(_tile(room, col, row))
			col = tiles.find("H", col + 1)
	for door: Dictionary in room.get("doors", []):
		var at := _tile(room, int(door["c"]), int(door["r"]))
		exits.append(at)
		if String(room.get("host", "")).begins_with("dorm"): forbidden.append(at)
	for edge: Dictionary in nav.edges:
		var a: Dictionary = nav.nodes[edge["a"]]
		var b: Dictionary = nav.nodes[edge["b"]]
		if a["scene"] == b["scene"]: continue
		for key: String in [edge["a"], edge["b"]]:
			var p: Dictionary = nav.nodes[key]
			if p["scene"] != scene: continue
			var at := xy(p)
			if not exits.has(at): exits.append(at)
			if "lift" in key or "dorm" in key and ("entry" in key or scene == "out"):
				if not forbidden.has(at): forbidden.append(at)
	_places[scene] = {"forbidden": forbidden, "exits": exits}
	return _places[scene]


static func _tile(room: Dictionary, col: int, row: int) -> Vector2:
	return Vector2(float(room["ox"]) + (col + 0.5) * float(room["tw"]), float(room["oy"]) + (row + 0.5) * float(room["th"]))


func intercept(nav: PatrolNav, seen: Dictionary, heading: Array) -> Dictionary:
	var move := Vector2(float(heading[0]), float(heading[1])).normalized()
	var scene := String(seen["scene"])
	if move.length_squared() < 0.01 or special(scene) or nav.grid(scene).is_empty(): return {}
	var best := {}
	var length := INF
	for at: Vector2 in places(nav, scene)["exits"]:
		var delta := at - xy(seen)
		if move.dot(delta.normalized()) < 0.5 or delta.length() < 6.0 or delta.length() >= length: continue
		var q := nav.snap(scene, PatrolNav.point(scene, at.x, at.y, float(seen["fy"])))
		if q.is_empty(): continue
		var cost := nav.length(nav.path(seen, q))
		if cost < length:
			best = q
			length = cost
	return best
