class_name PatrolModule
extends FeatureModule
## The school's single resident patroller, ported from modules/patrol-world/world.js, patrol.js
## (locker hiding) and attendance.js (reference wd-fz.github.io@0bf508a). Authority lives here:
## position, behaviour, locking, searching, transitions between scenes, region reports, the
## lift-door rush and the catch. Scenes only draw it.
##
## Context in, events out: the app calls `set_context()` with the player's state before `tick()` and
## hiding calls, then drains `take_events()` (kill / violation / remove_item / notice / toast).
## Phone reports, hearing, driving, capture hooks and broadcast zones connect through the app.
## The void-maze gateway retains its original elevator and uses height-aware navigation.

const STATE_VERSION := 1
const ROUTE_VERSION := 5
const TRAVEL_CD := 8.0
const TRAVEL_MIN := 240.0
const TRAVEL_MAX := 480.0
const TRAVEL_CLEAR := 260.0
const CHASE_MIN := 58.0
const SPRINT_HEARING := 216.0
const MUFFLED_HEARING := 108.0
const SAN_SECTOR := 180.0
const SAN_REPORT_INTERVAL := 12.0
## Distances are in campus units (9 units/metre). Thresholds remain 25 / 50 / 75.
const ALERT := [
	{"see": 288.0, "lock": 252.0, "lock_time": 1.0, "speed": 1.0, "search": 3.0},
	{"see": 315.0, "lock": 279.0, "lock_time": 0.9, "speed": 1.03, "search": 6.0},
	{"see": 342.0, "lock": 306.0, "lock_time": 0.8, "speed": 1.05, "search": 10.0},
	{"see": 378.0, "lock": 342.0, "lock_time": 0.75, "speed": 1.08, "search": 15.0},
]
const CATCH := 19.0
const LIFT_RUSH_MIN := 2.2
const LIFT_REACH := 7.0
const BEHAVIORS := ["patrol", "investigate", "chase", "search", "return", "transit"]
const U2M := CampusGeometry.U2M

var nightmare: NightmarePatrol
var nav: PatrolNav
var elevator: ElevatorModule
var zones: Array = []
var route_nodes: Array = []
## Region reports that depend on another module (the broadcast room): inactive until it is ported.
var zone_active := func(_zone: Dictionary) -> bool: return false

var pat: Dictionary = {}
var hide: Dictionary = {}
var events: Array = []
## Presentation outputs (VisualState.patrolFlick / patrolRed).
var flick := 0.0
var red := 0.0

var _rooms: Dictionary = {}
var _c: Dictionary = {}
var _frame_path: Dictionary = {}
var _approach_cache: Dictionary = {}
var _halt := false
var _next_heard_sample := -INF
var _last_san_scene := ""
var _next_san_report := -INF


func _init(navigation: PatrolNav = null, rooms: Dictionary = {}, data: Dictionary = {},
		dream_rules: NightmarePatrol = null) -> void:
	nightmare = dream_rules if dream_rules != null else NightmarePatrol.new()
	nav = navigation
	_rooms = rooms
	zones = data.get("zones", [])
	route_nodes = data.get("route", {}).get("nodes", [])


func module_id() -> StringName:
	return &"patrol.world"


func state_version() -> int:
	return STATE_VERSION


# ---- state ----

static func fresh_pat() -> Dictionary:
	return {"version": 1, "state": "walk", "room": "admin1", "x": 0.0, "y": 0.0, "fy": 0.0, "behavior": "patrol",
		"permanent": false, "routeVersion": ROUTE_VERSION, "routeIndex": 1, "rejoin": false, "cycle": 0, "lockerMemory": {},
		"memoryVisit": null, "transition": null, "lock": 0.0, "locked": false, "cited": false, "lost": 0.0, "lastSeen": null,
		"search": 0.0, "searchPlan": {}, "heading": [0.0, 0.0], "queue": [], "investigation": null, "wirelessSignal": null, "sense": null, "regionSeq": 0, "lastRegion": null,
		"respawn": 0.0, "safety": 3.6, "warning": 0.0, "near": false, "blinkCD": TRAVEL_CD, "afterBlink": 0.22, "step": 0.0,
		"stuck": 0, "diagnostic": null, "mazeGateway":null,"doorRush": null, "absence": "", "nightmare": NightmarePatrol.fresh()}


func reset() -> void:
	pat = fresh_pat()
	hide = {"on": false, "c": 0, "r": 0, "seen": false, "t": 0.0, "near": false}
	events = []
	flick = 0.0
	red = 0.0
	_frame_path = {}
	_approach_cache = {}
	_halt = false
	_next_heard_sample = -INF
	_last_san_scene = ""
	_next_san_report = -INF
	_c = {}
	if nav != null and nav.nodes.has("admin1:stairs"):
		_put(nav.nodes["admin1:stairs"])


func capture() -> Dictionary:
	return {"pat": pat.duplicate(true), "hide": hide.duplicate(true)}


func validate(data: Dictionary) -> String:
	var p: Variant = data.get("pat")
	var h: Variant = data.get("hide")
	if not p is Dictionary or not h is Dictionary:
		return "巡察状态无效"
	for key: String in ["x", "y", "fy", "lock", "lost", "search", "respawn", "safety", "warning", "blinkCD", "afterBlink", "step"]:
		if not SaveSchema.number_in(p.get(key), -1e7, 1e7):
			return "巡察数值无效：%s" % key
	if not String(p.get("state", "")) in ["walk", "idle"] or not String(p.get("room", "")) is String:
		return "巡察状态无效"
	if not SaveSchema.is_integer(p.get("routeIndex"), 0, 100000) or not SaveSchema.is_integer(p.get("cycle"), 0, 1000000000):
		return "巡察路线无效"
	for key: String in ["permanent", "locked", "cited", "rejoin", "near"]:
		if not p.get(key) is bool:
			return "巡察标志无效：%s" % key
	if not h.get("on") is bool or not SaveSchema.is_integer(h.get("c"), 0, 1000) or not SaveSchema.is_integer(h.get("r"), 0, 1000):
		return "躲藏状态无效"
	var gate: Variant=p.get("mazeGateway")
	if gate!=null and (not gate is Dictionary or not gate.get("host") in ElevatorModule.HOSTS or not SaveSchema.is_integer(gate.get("origin"),1,5)):
		return "特殊空间入口无效"
	if not PatrolSearch.valid_heading(p.get("heading", [0.0, 0.0])) or not PatrolSearch.valid_plan(p.get("searchPlan", {})):
		return "巡察搜查记录无效"
	if p.has("nightmare") and not NightmarePatrol.valid(p["nightmare"]):
		return "梦魇巡察记录无效"
	if p.get("lastSeen") != null and not PatrolSearch.valid_point(p["lastSeen"]):
		return "巡察目击位置无效"
	if p.get("sense") != null and (not valid_sense(p["sense"]) or not _navigable(p["sense"]["point"]["scene"])):
		return "巡察感知记录无效"
	for point: Dictionary in p.get("searchPlan", {}).get("points", []):
		if not _navigable(point["scene"]):
			return "巡察搜查场景无效"
	return ""


func restore(data: Dictionary) -> void:
	var saved: Dictionary = data["pat"].duplicate(true)
	var base := fresh_pat()
	if int(saved.get("version", 0)) != 1 or int(saved.get("routeVersion", 0)) != ROUTE_VERSION:
		reset()
		pat["permanent"] = bool(saved.get("permanent", false))
		return
	pat = base
	for key: String in base:
		if saved.has(key):
			pat[key] = saved[key]
	pat["nightmare"] = NightmarePatrol.fresh().merged(pat["nightmare"], true)
	if nightmare_ability() != "" and nightmare_ability() not in nightmare.enabled():
		suspend_nightmare()
	for key: String in ["routeIndex", "cycle", "regionSeq", "stuck"]:
		pat[key] = int(pat[key])
	pat["lock"] = clampf(float(pat["lock"]), 0.0, 1.0)
	pat["respawn"] = clampf(float(pat["respawn"]), 0.0, 30.0)
	pat["safety"] = clampf(float(pat["safety"]), 0.0, 3.6)
	pat["warning"] = clampf(float(pat["warning"]), 0.0, 3.6)
	if not String(pat["behavior"]) in BEHAVIORS:
		pat["behavior"] = "patrol"
	if pat["lastSeen"] == null and (pat["locked"] or (pat["behavior"] == "chase" and not pat["permanent"])):
		_clear_chase()
	pat["routeIndex"] = clampi(int(pat["routeIndex"]), 0, maxi(0, route_nodes.size() - 1))
	if not _navigable(String(pat["room"])):
		_put(nav.nodes["admin1:stairs"])
		pat["transition"] = null
		pat["safety"] = 3.6
	if pat["mazeGateway"]!=null: pat["mazeGateway"]["origin"]=int(pat["mazeGateway"]["origin"])
	if pat["room"]=="lift_dream" and pat["transition"]==null and nav.maze!=null and not nav.maze.supported(position()):
		_put(spawn())
		pat["safety"]=3.6
	var h: Dictionary = data["hide"]
	hide = {"on": bool(h["on"]), "c": int(h["c"]), "r": int(h["r"]), "seen": bool(h.get("seen", false)), "t": 0.0, "near": bool(h.get("near", false))}
	_frame_path = {}
	_approach_cache = {}
	_halt = false
	flick = 0.0
	red = 0.0


func _navigable(scene: String) -> bool:
	return nav != null and ((scene=="lift_dream" and nav.maze!=null) or nav.is_stairwell(scene) or not nav.grid(scene).is_empty())


func set_context(ctx: Dictionary) -> void:
	_c = ctx


func alert_level() -> int:
	var violation := float(_c.get("viol", 0.0))
	return mini(3, int(clampf(violation, 0.0, 100.0) / 25.0)) if is_finite(violation) else 0


func sight_range() -> float:
	return float(ALERT[alert_level()]["see"]) * _pack_visibility()


func lock_range() -> float:
	return float(ALERT[alert_level()]["lock"]) * _pack_visibility()


func _pack_visibility() -> float:
	return 1.20 if _c.get("exposed_pack", false) else 1.0


func chase_speed() -> float:
	return maxf(nav.chase, CHASE_MIN) * float(ALERT[alert_level()]["speed"]) * float(_c.get("chase_speed_mul", 1.0))


func take_events() -> Array:
	var out := events
	events = []
	return out


func _emit(kind: String, payload: Dictionary = {}) -> void:
	var e := payload.duplicate()
	e["kind"] = kind
	events.append(e)


# ---- helpers ----

func position() -> Dictionary:
	return PatrolNav.point(String(pat["room"]), float(pat["x"]), float(pat["y"]), float(pat["fy"]))


func _put(p: Dictionary) -> void:
	pat["room"] = String(p["scene"])
	pat["x"] = float(p["x"])
	pat["y"] = float(p["y"])
	pat["fy"] = float(p.get("fy", 0.0))


func spawn() -> Dictionary:
	return nav.nodes["admin1:stairs"]


func _player_scene() -> String:
	return String(_c.get("scene", ""))


func player_point() -> Dictionary:
	return PatrolNav.point(_player_scene(), float(_c.get("x", 0.0)), float(_c.get("y", 0.0)), float(_c.get("fy", 0.0)))


func same() -> bool:
	return not bool(_c.get("car_chase", false)) and pat["room"] == _player_scene() and pat["transition"] == null \
		and absf(float(pat["fy"]) - float(_c.get("fy", 0.0))) < 1.3


func distance() -> float:
	return Vector2(float(_c.get("x", 0.0)) - float(pat["x"]), float(_c.get("y", 0.0)) - float(pat["y"])).length() if same() else INF


func hear_distance() -> float:
	return 200.0


func _locker_front(scene: String, c: int, r: int) -> Vector2:
	var room: Dictionary = _rooms[scene]
	return Vector2(float(room["ox"]) + (c + 0.5) * float(room["tw"]), float(room["oy"]) + (r + 1.5) * float(room["th"]))


func _tile_point(scene: String, c: float, r: float) -> Dictionary:
	var room: Dictionary = _rooms[scene]
	return PatrolNav.point(scene, float(room["ox"]) + (c + 0.5) * float(room["tw"]), float(room["oy"]) + (r + 0.5) * float(room["th"]))


func _zone_by_id(id: Variant) -> Dictionary:
	for z: Dictionary in zones:
		if z["id"] == id:
			return z
	return {}


func approach() -> Dictionary:
	if bool(_c.get("car_chase", false)):
		return {}
	var a := player_point()
	var tr: Variant = pat["transition"]
	var b: Dictionary = tr["to"] if tr != null else position()
	var key := "%s:%d:%d:%d:%s:%d:%d:%d:%d" % [a["scene"], roundi(float(a["x"]) / 4.0), roundi(float(a["y"]) / 4.0), roundi(float(a["fy"]) * 10.0),
		b["scene"], roundi(float(b["x"]) / 4.0), roundi(float(b["y"]) / 4.0), roundi(float(b.get("fy", 0.0)) * 10.0), int(ceil(float(tr["remaining"]) * 2.0)) if tr != null else 0]
	if _approach_cache.get("key") == key:
		return _approach_cache["value"]
	var m := nav.approach(a, b, 220.0)
	if not m.is_empty() and tr != null:
		m["distance"] = float(m["distance"]) + float(tr["remaining"]) * nav.speed
	_approach_cache = {"key": key, "value": m}
	return m


## Regions with door-access reporting (PATROL_ZONES); the cell bounds exclude the right/lower edge.
func region() -> Variant:
	var room: Variant = _rooms.get(_player_scene())
	if room == null:
		return null
	var c := (float(_c.get("x", 0.0)) - float(room["ox"])) / float(room["tw"])
	var r := (float(_c.get("y", 0.0)) - float(room["oy"])) / float(room["th"])
	for z: Dictionary in zones:
		if z["scene"] == _player_scene() and c >= float(z["c0"]) and c < float(z["c1"]) and r >= float(z["r0"]) and r < float(z["r1"]):
			if not z.has("when") or bool(zone_active.call(z)):
				return z["id"]
	return null


func eligible() -> bool:
	if bool(_c.get("dead", false)) or not bool(_c.get("playing", true)):
		return false
	if bool(_c.get("night", false)):
		return _player_scene() == "out"
	if region() != null:
		return true
	var room: Variant = _rooms.get(_player_scene())
	return room != null and room["host"] in ["teach", "admin", "lab"] and room.get("floor") != null and int(room["floor"]) >= 1 and int(room["floor"]) <= 5 and String(_c.get("need_where", "")) == "教室"


func exempt() -> bool:
	return (bool(_c.get("seated", false)) and bool(_c.get("at_seat", false))) or bool(_c.get("on_leave", false)) \
		or (bool(_c.get("excused", false)) and not bool(_c.get("night", false)) and region() == null)


## patrolCamouflage hook: the dismissal crowd hides the player entirely.
var camouflage: Callable


func camouflaged() -> bool:
	return bool(_c.get("handling_plane", false)) or (camouflage.is_valid() and bool(camouflage.call()))


func hunting() -> bool:
	return not camouflaged() and (bool(pat["permanent"]) or (eligible() and not exempt()))


func chasing() -> bool:
	return pat["behavior"] == "chase" and (bool(pat["permanent"]) or (bool(pat["locked"]) and pat["lastSeen"] != null)) \
		and float(pat["safety"]) <= 0.0 and not local_quiet() and hunting()


func sees() -> bool:
	return not camouflaged() and pat["state"] == "walk" and same() and not bool(hide["on"]) and distance() <= sight_range() and nav.los(position(), player_point())


static func valid_sense(report: Variant) -> bool:
	if not report is Dictionary or not report.get("kind") in ["sprint", "san", "cola"]: return false
	return PatrolSearch.valid_point(report.get("point")) and SaveSchema.number_in(report.get("remaining"), 0.0, 70.0)


func sprint_report() -> Dictionary:
	if not bool(_c.get("running", false)) or camouflaged() or bool(hide["on"]) or pat["state"] != "walk" \
			or pat["transition"] != null or bool(_c.get("car_chase", false)):
		return {}
	if bool(_c.get("night", false)) and _player_scene() != "out": return {}
	if same() and distance() > SPRINT_HEARING: return {}
	var now := float(_c.get("active_seconds", 0.0))
	if now < _next_heard_sample: return {}
	_next_heard_sample = now + 0.55
	var feet := player_point()
	var from := position()
	if not (same() and nav.los(from, feet)):
		var around := nav.approach(from, feet, MUFFLED_HEARING)
		if around.is_empty() or float(around["distance"]) > MUFFLED_HEARING: return {}
	return {"kind": "sprint", "point": feet, "remaining": 12.0}


## A SAN report identifies the affected floor or outdoor sector. The direction
## of travel, exact position and current hiding spot are never included.
func sanity_report(scene: String, feet: Vector2, now: float) -> Dictionary:
	if scene == _last_san_scene and now < _next_san_report: return {}
	var point: Dictionary
	if scene == "out":
		var centre := feet.snappedf(SAN_SECTOR)
		point = nav.snap(scene, PatrolNav.point(scene, centre.x, centre.y))
	else:
		var room: Dictionary = _rooms.get(scene, {})
		if room.is_empty() or scene in CampusSpace.SEPARATE or not _navigable(scene):
			return {}
		var landing := String(scene) + ":stairs"
		if nav.nodes.has(landing):
			point = nav.nodes[landing].duplicate()
		else:
			var x := float(room["ox"]) + float(room["cols"]) * float(room["tw"]) * 0.5
			var y := float(room["oy"]) + float(room["rows"]) * float(room["th"]) * 0.5
			point = nav.snap(scene, PatrolNav.point(scene, x, y))
	if point.is_empty(): return {}
	_last_san_scene = scene
	_next_san_report = now + SAN_REPORT_INTERVAL
	return {"kind": "san", "point": point, "remaining": 70.0}


func cola_report(scene: String, at: Vector2) -> Dictionary:
	var point := nav.snap(scene, PatrolNav.point(scene, at.x, at.y))
	return {"kind": "cola", "point": point, "remaining": 24.0} if not point.is_empty() else {}


func use_sense(report: Dictionary) -> void:
	if report.is_empty(): return
	var current: Variant = pat["sense"]
	if current != null:
		if current["kind"] in ["sprint", "cola"] and report["kind"] == "san": return
		if current["kind"] == report["kind"] and current["point"] == report["point"]: return
	pat["sense"] = report
	_frame_path = {}


func local_quiet() -> bool:
	var calm_here: bool = float(_c.get("calm", 0.0)) > 0.0 and String(_c.get("calm_room", "")) == pat["room"]
	var checking_here: bool = String(_c.get("inspection_room", "")) == pat["room"]
	return same() and distance() < 190.0 and (checking_here or calm_here)


func locker_target() -> Dictionary:
	if not same() or not bool(hide["on"]) or not (bool(pat["permanent"]) or bool(hide["seen"])):
		return {}
	var f := _locker_front(_player_scene(), int(hide["c"]), int(hide["r"]))
	return PatrolNav.point(_player_scene(), f.x, f.y, float(_c.get("fy", 0.0)))


func threat() -> bool:
	if camouflaged():
		return false
	if pat["state"] != "walk" or not same() or float(pat["safety"]) > 0.0 or local_quiet() or distance() > sight_range():
		return false
	var cabinet := locker_target()
	if not cabinet.is_empty():
		return nav.los(position(), cabinet) and (bool(pat["locked"]) or bool(pat["permanent"]))
	return not bool(hide["on"]) and (bool(pat["locked"]) or bool(pat["permanent"])) and nav.los(position(), player_point())


func hide_threat() -> bool:
	if not bool(hide["on"]) or not same() or not hunting() or float(pat["safety"]) > 0.0 or local_quiet() or pat["state"] != "walk" or distance() > sight_range():
		return false
	var f := _locker_front(_player_scene(), int(hide["c"]), int(hide["r"]))
	return nav.los(position(), PatrolNav.point(_player_scene(), f.x, f.y, float(_c.get("fy", 0.0))))


func local_chase() -> bool:
	return chasing() and threat()


func local_threat() -> bool:
	return threat() or hide_threat()


## SAN pressure the patroller adds for the fear system (not used by the ported rules yet).
func pressure() -> float:
	return 0.35 if threat() else (0.18 if hide_threat() else 0.0)


func _grip(msg: String) -> void:
	_emit("kill", {"msg": msg, "fx": "grip", "source": "patrol", "retargeted": not String(pat["nightmare"]["transferred"]).is_empty()})
	_halt = true


func _clear_chase() -> void:
	var active: bool = pat["behavior"] == "chase" or bool(pat["locked"]) or pat["lastSeen"] != null or float(pat["search"]) > 0.0 or bool(pat["cited"])
	pat["doorRush"] = null
	pat["cited"] = false
	pat["lock"] = 0.0
	pat["locked"] = false
	pat["lost"] = 0.0
	pat["lastSeen"] = null
	pat["search"] = 0.0
	pat["searchPlan"] = {}
	pat["heading"] = [0.0, 0.0]
	pat["nightmare"]["transferred"] = ""
	if active:
		pat["rejoin"] = true
		pat["behavior"] = "investigate" if pat["investigation"] != null else "return"
		_frame_path = {}


func clear_chase() -> void:
	_clear_chase()


## story.js survivalReset -> PatrolWorld.rescued: it loses interest and gives the player 3.6 s.
func rescued() -> void:
	hide["seen"] = false
	pat["permanent"] = false
	pat["wirelessSignal"] = null
	pat["sense"] = null
	_clear_chase()
	pat["rejoin"] = true
	pat["safety"] = 3.6
	suspend_nightmare()
	red = 0.0


## An outing the player registered and then did not honour (attendance.js settle): permanent chase.
func registered_absence(id: String) -> void:
	pat["permanent"] = true
	pat["absence"] = id
	pat["behavior"] = "chase"
	_frame_path = {}
	_emit("toast", {"text": "外出登记后未归：持续追踪已生效，重新登记和假条不能解除。"})


func _banish() -> void:
	suspend_nightmare()
	pat["doorRush"] = null
	pat["state"] = "idle"
	pat["respawn"] = 30.0
	pat["rejoin"] = true
	pat["locked"] = false
	pat["lock"] = 0.0
	pat["lost"] = 0.0
	pat["lastSeen"] = null
	pat["search"] = 0.0
	pat["searchPlan"] = {}
	pat["heading"] = [0.0, 0.0]
	pat["cited"] = false
	hide["seen"] = false
	pat["transition"] = null
	pat["warning"] = 0.0
	pat["near"] = false
	_frame_path = {}
	flick = 0.0
	red = 0.0
	_emit("notice", {"text": "我：符纸烧成了灰。高个子的身影随之散开。"})


func _enqueue(id: String) -> void:
	for e: Dictionary in pat["queue"]:
		if e["regionId"] == id:
			return
	var inv: Variant = pat["investigation"]
	if inv != null and inv["regionId"] == id:
		return
	pat["regionSeq"] = int(pat["regionSeq"]) + 1
	pat["queue"].append({"regionId": id, "sequence": pat["regionSeq"], "enteredAt": float(_c.get("active_seconds", 0.0))})
	var zone := _zone_by_id(id)
	if not zone.is_empty() and zone.get("marked", false):
		_emit("toast", {"text": "区域门禁已上报：%s。巡察者将前往调查。" % zone["label"]})


func _observation(id: String) -> Dictionary:
	var z := _zone_by_id(id)
	if z.is_empty():
		return {}
	return nav.snap(String(z["scene"]), _tile_point(String(z["scene"]), float(z["observe"][0]), float(z["observe"][1])))


func _landing(host: String, floor: int) -> Dictionary:
	var id := "%s%d" % [host, floor]
	return _tile_point(id, 20.0 if host == "teach" else 10.0, 20.0 if host == "teach" else 18.0)


func _permanent_target() -> Dictionary:
	var scene := _player_scene()
	if scene in ElevatorModule.CARS and elevator != null and not elevator.ride.is_empty():
		var ride: Dictionary = elevator.ride
		var floor := int(ride["target"]) if ride["phase"] == "moving" else int(ride["origin"])
		var landing := _landing(String(ride["host"]), floor)
		return PatrolNav.point("%s%d" % [ride["host"], floor], landing["x"], landing["y"])
	var cabinet := locker_target()
	return cabinet if not cabinet.is_empty() else player_point()


## The phone network exposes a static position for three seconds (not wired until the phone exists).
func reveal_wireless() -> void:
	var p := _permanent_target()
	var locker: Variant = null
	if bool(hide["on"]):
		var f := _locker_front(_player_scene(), int(hide["c"]), int(hide["r"]))
		p = PatrolNav.point(_player_scene(), f.x, f.y, float(_c.get("fy", 0.0)))
		locker = {"scene": _player_scene(), "c": hide["c"], "r": hide["r"]}
	pat["wirelessSignal"] = {"point": p.duplicate(), "remaining": 3.0, "locker": locker}
	_frame_path = {}


## The phone camera's flash (camera.js flashNotice): in the same scene, walking, in sight within `see_mul`
## times its sight range, and you are not hidden: the lock jumps up, your spot is remembered, it searches.
func camera_flash(see_mul: float, lock: float) -> bool:
	if not same() or pat["state"] != "walk" or bool(hide["on"]) or distance() > sight_range() * see_mul:
		return false
	var me := player_point()
	if not nav.los(position(), me):
		return false
	pat["lock"] = maxf(float(pat["lock"]), lock)
	_remember(me)
	if not pat["locked"]:
		_begin_search()
	return true


func _remember(point: Dictionary) -> void:
	var previous: Variant = pat["lastSeen"]
	if previous != null and previous["scene"] == point["scene"]:
		var move := Vector2(float(point["x"]) - float(previous["x"]), float(point["y"]) - float(previous["y"]))
		if move.length() > 0.001 and move.length() < sight_range():
			move = move.normalized()
			pat["heading"] = [move.x, move.y]
	else:
		pat["heading"] = [0.0, 0.0]
	pat["lastSeen"] = point.duplicate()


func _begin_search() -> void:
	if pat["lastSeen"] == null:
		return
	var tier := alert_level()
	pat["search"] = float(ALERT[tier]["search"])
	var origin: Dictionary = pat["lastSeen"]
	var memory := {}
	var known: Variant = pat["lockerMemory"].get(origin["scene"])
	if known != null and _rooms.has(origin["scene"]):
		var front := _locker_front(origin["scene"], int(known["c"]), int(known["r"]))
		memory = PatrolNav.point(origin["scene"], front.x, front.y, float(origin.get("fy", 0.0)))
		memory.merge({"kind": "locker", "c": known["c"], "r": known["r"]})
	pat["searchPlan"] = PatrolSearch.make(nav, origin, pat["heading"], memory, tier, float(pat["search"]))
	_enhance_search(memory)
	pat["behavior"] = "search"
	pat["stuck"] = 0
	pat["diagnostic"] = null
	_frame_path = {}


func _lose_sight() -> void:
	pat["locked"] = false
	pat["lock"] = 0.0
	pat["doorRush"] = null
	if not pat["permanent"]:
		_begin_search()
	_frame_path = {}


func _search_goal() -> Dictionary:
	if pat["searchPlan"].is_empty():
		# Older saves have only a remaining dwell timer and a lastSeen point.
		var remaining := float(pat["search"])
		_begin_search()
		pat["search"] = minf(remaining, float(pat["search"]))
	var plan: Dictionary = pat["searchPlan"]
	if int(plan.get("index", 0)) == 0 and plan.has("intercept"): return plan["intercept"]
	return plan["points"][int(plan["index"])] if not plan.is_empty() else {}


func _try_lock() -> bool:
	if bool(_c.get("has_seal", false)):
		_emit("remove_item", {"id": "seal"})
		_banish()
		return false
	pat["locked"] = true
	pat["lock"] = 1.0
	pat["behavior"] = "chase"
	pat["search"] = 0.0
	pat["searchPlan"] = {}
	_frame_path = {}
	if not pat["permanent"] and not pat["cited"]:
		pat["cited"] = true
		_emit("violation", {"amount": 8.0})
	return true


## A remembered locker is inspected only after physically reaching its front. Unknown lockers
## never become targets, and protected/hidden player coordinates do not enter the search planner.
func _inspect_search_locker(goal: Dictionary) -> bool:
	if goal.get("kind") != "locker" or not hide["on"] or not same() or not hunting() \
			or int(goal["c"]) != int(hide["c"]) or int(goal["r"]) != int(hide["r"]) \
			or float(pat["safety"]) > 0.0 or float(pat["warning"]) > 0.0 or float(pat["afterBlink"]) > 0.0 or not nav.los(position(), goal):
		return false
	hide["seen"] = true
	_remember(goal)
	pat["lost"] = 0.0
	_try_lock()
	return true


func _search_step(dt: float, goal: Dictionary) -> void:
	if pat["locked"] or pat["permanent"] or float(pat["search"]) <= 0.0:
		return
	var plan: Dictionary = pat["searchPlan"]
	if plan.is_empty() or goal.is_empty():
		_clear_chase()
		return
	plan["ttl"] = maxf(0.0, float(plan["ttl"]) - dt)
	var at_goal: bool = pat["transition"] == null and pat["room"] == goal["scene"] and _dist3(position(), goal) < 6.0
	if at_goal and int(plan["index"]) == 0:
		plan["arrived"] = true
	if plan["arrived"]:
		# Once at the last sighting, both walking and watching consume this fixed budget.
		pat["search"] = maxf(0.0, float(pat["search"]) - dt)
	if at_goal and _inspect_search_locker(goal):
		return
	plan["wait"] = float(plan["wait"]) + dt if at_goal else 0.0
	if float(pat["search"]) <= 0.0 or float(plan["ttl"]) <= 0.0:
		_clear_chase()
		return
	var blocked: bool = int(pat["stuck"]) > 0 and pat["transition"] == null
	if blocked and (int(plan["index"]) == 0 or int(plan["index"]) + 1 >= plan["points"].size()):
		_clear_chase()
	elif (blocked or float(plan["wait"]) >= 1.0) and int(plan["index"]) + 1 < plan["points"].size():
		plan["index"] = int(plan["index"]) + 1
		plan["wait"] = 0.0
		pat["stuck"] = 0
		_frame_path = {}


## Where the patroller wants to go now, by priority (world.js target).
func _target() -> Dictionary:
	if pat["permanent"] and not camouflaged():
		pat["behavior"] = "chase"
		return _permanent_target()
	if pat["locked"] and pat["lastSeen"] != null:
		pat["behavior"] = "chase"
		return pat["lastSeen"]
	if float(pat["search"]) > 0.0:
		pat["behavior"] = "search"
		return _search_goal()
	var sig: Variant = pat["wirelessSignal"]
	if sig != null:
		var p: Dictionary = sig["point"]
		pat["behavior"] = "investigate"
		if p["scene"] == "bell1" or p["scene"] == "lift_dream" or nav.is_stairwell(String(p["scene"])):
			return p
		var snapped := nav.snap(String(p["scene"]), p)
		return snapped if not snapped.is_empty() else p
	var sensed: Variant = pat["sense"]
	if sensed != null and (not bool(_c.get("night", false)) or sensed["point"]["scene"] == "out"):
		pat["behavior"] = "investigate"
		return sensed["point"]
	if pat["investigation"] == null and not (pat["queue"] as Array).is_empty():
		var first: Dictionary = pat["queue"].pop_front()
		first["remaining"] = 6.0
		pat["investigation"] = first
	if pat["investigation"] != null:
		pat["behavior"] = "investigate"
		return _observation(pat["investigation"]["regionId"])
	var mem: Variant = pat["lockerMemory"].get(pat["room"])
	if pat["memoryVisit"] == null and mem != null and int(mem["cycle"]) != int(pat["cycle"]):
		pat["memoryVisit"] = {"scene": pat["room"], "c": mem["c"], "r": mem["r"], "remaining": 4.0}
		mem["cycle"] = pat["cycle"]
	if pat["memoryVisit"] != null:
		var m: Dictionary = pat["memoryVisit"]
		var f := _locker_front(String(m["scene"]), int(m["c"]), int(m["r"]))
		pat["behavior"] = "investigate"
		return PatrolNav.point(String(m["scene"]), f.x, f.y)
	if pat["rejoin"]:
		var nearest := nav.nearest_route(position(), route_nodes)
		if not nearest.is_empty():
			pat["routeIndex"] = route_nodes.find(nearest)
			pat["rejoin"] = false
			pat["behavior"] = "return"
			_frame_path = {}
		else:
			pat["behavior"] = "return"
	if pat["behavior"] == "return":
		return nav.nodes[route_nodes[int(pat["routeIndex"])]]
	pat["behavior"] = "patrol"
	return nav.nodes[route_nodes[int(pat["routeIndex"]) % route_nodes.size()]]


func _patrol_route(a: Dictionary, b: Dictionary) -> Dictionary:
	var prev: String = route_nodes[maxi(0, int(pat["routeIndex"]) - 1)]
	var next: String = route_nodes[int(pat["routeIndex"])]
	var from: Dictionary = nav.nodes[prev]
	var edge := {}
	for e: Dictionary in nav.edges:
		if (e["a"] == prev and e["b"] == next) or (e["b"] == prev and e["a"] == next):
			edge = e
			break
	if edge.is_empty():
		return {}
	if from["scene"] == b["scene"]:
		return {"points": nav.path(a, b)} if a["scene"] == b["scene"] else _maze_route(a, from)
	if a["scene"] != from["scene"]:
		return _maze_route(a, from)
	if Vector2(float(a["x"]) - float(from["x"]), float(a["y"]) - float(from["y"])).length() > 3.0:
		return {"points": nav.path(a, from)}
	return {"transition": {"from": a.duplicate(), "to": b.duplicate(), "kind": edge["kind"], "remaining": float(edge["weight"]), "total": float(edge["weight"])}}


func _maze_route(a: Dictionary, b: Dictionary) -> Dictionary:
	if nav.maze==null or (a["scene"]!="lift_dream" and b["scene"]!="lift_dream"): return nav.route(a,b)
	var gate: Dictionary=pat["mazeGateway"] if pat["mazeGateway"]!=null else {"host":"teach","origin":1}
	var floor_id: String=gate["host"]+str(int(gate["origin"]))
	var w:=CampusGeometry.tile_center(_rooms[floor_id],20 if gate["host"]=="teach" else 10,20 if gate["host"]=="teach" else 18)
	var landing:=PatrolNav.point(floor_id,w.x,w.y)
	if b["scene"]=="lift_dream" and a["scene"]!="lift_dream":
		if a["scene"]==floor_id and Vector2(a["x"]-landing["x"],a["y"]-landing["y"]).length()<6:
			return {"transition":{"from":a.duplicate(),"to":nav.maze.point(0,0),"remaining":2.0,"total":2.0,"kind":"special"}}
		return nav.route(a,landing)
	if a["scene"]=="lift_dream" and b["scene"]!="lift_dream":
		var exit: Dictionary=nav.maze.shape.cfg["exits"][0]
		var q:=nav.maze.point(exit["x"],exit["z"],exit["h"])
		if Vector2(a["x"]-q["x"],a["y"]-q["y"]).length()<7 and absf(a.get("fy",0)-q["fy"])<1:
			return {"transition":{"from":a.duplicate(),"to":landing,"remaining":2.0,"total":2.0,"kind":"special"}}
		return {"points":nav.path(a,q)}
	return nav.route(a,b)


func _prepare_path(goal: Dictionary) -> bool:
	var a := position()
	var key := "%s:%d:%d:%d" % [goal["scene"], roundi(float(goal["x"]) / 3.0), roundi(float(goal["y"]) / 3.0), roundi(float(goal.get("fy", 0.0)) * 10.0)]
	if _frame_path.get("key") == key and not (_frame_path.get("points", []) as Array).is_empty():
		return true
	var route_result := _patrol_route(a, goal) if pat["behavior"] == "patrol" else _maze_route(a, goal)
	var pts: Variant = route_result.get("points") if not route_result.is_empty() else null
	if pts != null and (pts as Array).is_empty():
		pts = null
	var tr: Variant = route_result.get("transition") if not route_result.is_empty() else null
	if route_result.is_empty() or (pts == null and tr == null):
		pat["stuck"] = int(pat["stuck"]) + 1
		if int(pat["stuck"]) % 4 == 1:
			pat["diagnostic"] = "暂不可达，重规划：%s → %s" % [a["scene"], goal["scene"]]
		_frame_path = {}
		return false
	if tr != null and tr["kind"] == "stair-portal":
		_put(tr["to"])
		_frame_path = {}
		return false
	if tr != null:
		pat["transition"] = tr
		pat["behavior"] = "transit"
		_frame_path = {}
		return false
	var points: Array = (pts as Array).duplicate()
	if points.size() > 1 and nav.segment(a, points[1]):
		points.pop_front()
	_frame_path = {"key": key, "points": points}
	return true


func nightmare_ability() -> String:
	return String(pat["nightmare"]["ability"])


func movement_speed(chasing: bool) -> float:
	var speed := chase_speed() if chasing else nav.speed
	return minf(speed * 1.25, chase_speed() * 1.1) if nightmare_ability() == "haste" else speed


func _unobserved(point: Dictionary) -> bool:
	var verify: Callable = _c.get("unobserved", Callable())
	return verify.is_valid() and bool(verify.call(point))


func _safe_landing(point: Dictionary) -> bool:
	var verify: Callable = _c.get("safe_landing", Callable())
	return verify.is_valid() and bool(verify.call(point))


func _all_clear(p: Dictionary, destination: bool = false) -> bool:
	var living: Array = _c.get("living_points", [player_point()])
	if living.is_empty(): return false
	for other: Dictionary in living:
		var metric := nav.approach(other, p, TRAVEL_CLEAR)
		if not metric.is_empty() and float(metric["distance"]) <= TRAVEL_CLEAR: return false
		if other["scene"] == p["scene"]:
			var a := NightmarePatrol.xy(other)
			var b := NightmarePatrol.xy(p)
			if a.distance_to(b) <= TRAVEL_CLEAR: return false
			# Outdoors uses the existing coarse campus sectors used by SAN reports.
			if destination and (a / SAN_SECTOR).floor() == (b / SAN_SECTOR).floor(): return false
	return true


func suspend_nightmare() -> void:
	if pat.is_empty(): return
	var previous := nightmare_ability()
	NightmarePatrol.suspend(pat["nightmare"])
	if previous != "": _end_search_ability(previous)


func transfer_allowed() -> bool:
	var scene := _player_scene()
	return not (exempt() or _c.get("excused", false) or _c.get("nightmare_paused", false) or local_quiet() or camouflaged()
		or not _navigable(scene) or NightmarePatrol.special(scene)
		or (bool(_c.get("night", false)) and String(_rooms.get(scene, {}).get("host", "")).begins_with("dorm")))


func transfer_point(member: String, current: Dictionary) -> Dictionary:
	var state: Dictionary = pat["nightmare"]
	var report: Dictionary = state["sightings"].get(member, {})
	if report.is_empty() or state["transfer_cooldowns"].has(member) or not _navigable(String(report["scene"])) or NightmarePatrol.special(report["scene"]):
		return {}
	var minimum := NightmarePatrol.TRANSFER_MIN_METRES / U2M
	for point: Dictionary in [report, current]:
		var distance_units := nav.travel_distance(position(), point)
		if not is_finite(distance_units) or distance_units < minimum: return {}
	return report.duplicate()


func begin_transfer(member: String, report: Dictionary) -> void:
	_clear_chase()
	pat["wirelessSignal"] = null
	pat["sense"] = null
	pat["investigation"] = null
	pat["memoryVisit"] = null
	pat["lastSeen"] = report
	pat["nightmare"]["transferred"] = member
	pat["nightmare"]["transfer_cooldowns"][member] = NightmarePatrol.TRANSFER_COOLDOWN
	_begin_search()


func _transfer_aggro() -> void:
	if pat["permanent"]: return
	if _c.get("cooperative", false):
		if chasing() or float(pat["search"]) > 0.0: _emit("transfer_request")
		return
	if pat["behavior"] != "investigate" or pat["locked"] or not transfer_allowed(): return
	if pat["sense"] == null and pat["investigation"] == null and pat["wirelessSignal"] == null: return
	var point := transfer_point(NightmarePatrol.SELF, player_point())
	if point.is_empty(): return
	begin_transfer(NightmarePatrol.SELF, point)
	_emit("patrol_cue", {"cue": "transfer_to", "point": position()})


func _nightmare_step(dt: float, protected_slice: bool = false) -> bool:
	if _c.get("diff") != "hard":
		if nightmare_ability() != "": suspend_nightmare()
		return false
	var scene := _player_scene()
	var paused := protected_slice or bool(_c.get("nightmare_paused", false)) or exempt() or float(pat["safety"]) > 0.0 or float(pat["warning"]) > 0.0 \
		or pat["transition"] != null or pat["doorRush"] != null or NightmarePatrol.special(scene) or NightmarePatrol.special(pat["room"]) \
		or (bool(_c.get("night", false)) and String(_rooms.get(scene, {}).get("host", "")).begins_with("dorm"))
	var previous := nightmare_ability()
	var s: Dictionary = pat["nightmare"]
	var outcome := nightmare.advance(s, dt, _c.get("run_seed", 0), not paused and _unobserved(position()), paused)
	if previous != nightmare_ability(): _end_search_ability(previous)
	if outcome == "transfer": _transfer_aggro()
	if outcome in NightmarePatrol.ABILITIES:
		_enhance_search()
	if outcome in ["haste", "memory", "intercept", "breath"]:
		var from := position()
		if outcome == "intercept" and pat["searchPlan"].has("intercept"): from = pat["searchPlan"]["intercept"]
		_emit("patrol_cue", {"cue": outcome, "point": from})
	return outcome == "teleport"


func _enhance_search(memory: Dictionary = {}) -> void:
	var plan: Dictionary = pat["searchPlan"]
	if plan.is_empty() or pat["lastSeen"] == null: return
	if nightmare_ability() == "memory" and not plan.has("memory_bonus"):
		var tier := int(plan["tier"])
		var bonus := float(ALERT[tier]["search"]) * 0.5
		pat["search"] = float(pat["search"]) + bonus
		plan["memory_bonus"] = bonus
		plan["ordinary_count"] = plan["points"].size()
		var longer := PatrolSearch.make(nav, pat["lastSeen"], pat["heading"], memory, tier, float(pat["search"]), true)
		for candidate: Dictionary in longer["points"]:
			if candidate not in plan["points"]:
				plan["points"].append(candidate)
				break
	elif nightmare_ability() == "intercept" and int(plan["index"]) == 0 and not plan["arrived"] and not plan.has("intercept"):
		var next := nightmare.intercept(nav, pat["lastSeen"], pat["heading"])
		if not next.is_empty():
			plan["intercept"] = next
			_frame_path = {}


func _end_search_ability(previous: String) -> void:
	var plan: Dictionary = pat["searchPlan"]
	if previous == "intercept" and plan.erase("intercept"):
		_frame_path = {}
	if previous != "memory" or not plan.has("memory_bonus"): return
	pat["search"] = maxf(0.0, float(pat["search"]) - float(plan["memory_bonus"]))
	plan["points"].resize(int(plan["ordinary_count"]))
	plan.erase("memory_bonus")
	plan.erase("ordinary_count")
	if int(plan["index"]) >= plan["points"].size() or float(pat["search"]) <= 0.0:
		_clear_chase()


func _nightmare_blink(goal: Dictionary, chasing: bool) -> bool:
	if float(pat["blinkCD"]) > 0.0 or float(pat["nightmare"]["cooldown"]) > 0.0 or goal.is_empty(): return false
	var origin := position()
	if chasing:
		var target: Variant = pat["lastSeen"]
		if target == null: return false
		var move := Vector2(float(pat["heading"][0]), float(pat["heading"][1]))
		var forbidden: Array = nightmare.places(nav, String(origin["scene"]))["forbidden"]
		var q := nightmare.chase_destination(nav, origin, target, move, forbidden, _safe_landing, int(pat["nightmare"]["rng"]))
		if q.is_empty(): return false
		_put(q)
		_frame_path = {}
		pat["afterBlink"] = 0.22
		pat["blinkCD"] = nightmare.teleport_cooldown
	else:
		if origin["scene"] != "out" or pat["behavior"] != "patrol": return false
		if not _prepare_path(goal) or not _travel_blink(true): return false
	pat["nightmare"]["cooldown"] = nightmare.teleport_cooldown
	pat["nightmare"]["blinks"] = int(pat["nightmare"]["blinks"]) + 1
	_emit("patrol_cue", {"cue": "teleport", "point": origin})
	return true


## Outdoor long jumps on a normal patrol only, never within 260 units of a reachable player.
func _travel_blink(enhanced: bool = false) -> bool:
	if float(pat["blinkCD"]) > 0.0 or pat["room"] != "out" or pat["behavior"] != "patrol" or pat["locked"] or pat["permanent"] \
			or float(pat["search"]) > 0.0 or pat["wirelessSignal"] != null or pat["investigation"] != null or pat["memoryVisit"] != null or _frame_path.is_empty():
		return false
	var player := player_point()
	var clear := func(p: Dictionary) -> bool:
		return not (player["scene"] == p["scene"] and Vector2(float(player["x"]) - float(p["x"]), float(player["y"]) - float(p["y"])).length() <= TRAVEL_CLEAR) \
			and nav.approach(player, p, TRAVEL_CLEAR).is_empty()
	if not clear.call(position()) or (enhanced and not _all_clear(position())):
		return false
	var points: Array = _frame_path["points"]
	var p := position()
	var cost := 0.0
	var count := 0
	var destination := {}
	for i in points.size():
		var q: Dictionary = points[i]
		if q["scene"] != "out":
			break
		cost += Vector2(float(q["x"]) - float(p["x"]), float(q["y"]) - float(p["y"])).length()
		if cost > TRAVEL_MAX:
			break
		p = q
		if cost >= TRAVEL_MIN and clear.call(q) and (not enhanced or (_all_clear(q, true) and _safe_landing(q))):
			count = i + 1
			destination = q
	if destination.is_empty():
		return false
	_put(destination)
	for _i in count:
		points.pop_front()
	pat["blinkCD"] = nightmare.teleport_cooldown if enhanced else TRAVEL_CD
	if _c.get("diff") == "hard": pat["nightmare"]["cooldown"] = nightmare.teleport_cooldown
	pat["afterBlink"] = 0.22
	return true


func _dist3(a: Dictionary, b: Dictionary) -> float:
	return Vector3(float(a["x"]) - float(b["x"]), float(a["y"]) - float(b["y"]), (float(a.get("fy", 0.0)) - float(b.get("fy", 0.0))) / U2M).length()


func _navigate(goal: Dictionary, budget: float) -> bool:
	var a := position()
	if goal.is_empty():
		return false
	if a["scene"] == goal["scene"] and _dist3(a, goal) < 6.0:
		return true
	if not _prepare_path(goal):
		return false
	if _travel_blink():
		budget = 0.0
	while budget > 1e-8 and not _frame_path.is_empty() and not (_frame_path["points"] as Array).is_empty():
		var points: Array = _frame_path["points"]
		var next: Dictionary = points[0]
		var p := position()
		var door := nav.door_at(next)
		if door.is_empty():
			door = nav.door_at(p)
		var d := _dist3(p, next)
		if d <= budget:
			_put(next)
			points.pop_front()
			budget -= d
		else:
			var t := budget / d
			_put(PatrolNav.point(String(p["scene"]), float(p["x"]) + (float(next["x"]) - float(p["x"])) * t, float(p["y"]) + (float(next["y"]) - float(p["y"])) * t,
				float(p.get("fy", 0.0)) + (float(next.get("fy", 0.0)) - float(p.get("fy", 0.0))) * t))
			budget = 0.0
	pat["stuck"] = 0
	pat["diagnostic"] = null
	return pat["room"] == goal["scene"] and _dist3(position(), goal) < 6.0


# ---- elevator door rush (calls out of the lift) ----

func _lift_front(room_id: String) -> Dictionary:
	var w := elevator.world(room_id, 0.75, 0.0)
	return PatrolNav.point(room_id, w.x, w.y)


## The doors finished closing with the patroller rushing: it is shut out and searches at the door.
func elevator_closed(host: String, floor: int) -> bool:
	var rush: Variant = pat["doorRush"]
	var room_id := "%s%d" % [host, floor]
	if rush == null or rush["host"] != host or int(rush["floor"]) != floor or pat["room"] != rush["scene"] or pat["state"] != "walk" or pat["transition"] != null \
			or not hunting() or float(pat["safety"]) > 0.0 or local_quiet():
		return false
	if elevator.door_amount(host, floor) > 0.0:
		return false
	var fp := _lift_front(room_id)
	pat["doorRush"] = null
	pat["locked"] = false
	pat["lock"] = 0.0
	_remember(fp)
	_begin_search()
	_emit("notice", {"text": "〔门外〕脚步停在了门口。", "keep": true})
	return true


func _lift_door() -> bool:
	var scene := _player_scene()
	var room: Variant = _rooms.get(scene)
	var rush: Variant = pat["doorRush"]
	var cabin: bool = room != null and room["host"] != "lift" and elevator != null and not elevator.frame(scene).is_empty() \
		and elevator.in_cabin(scene, Vector2(float(_c.get("x", 0.0)), float(_c.get("y", 0.0))))
	var open: float = elevator.door_amount(String(room["host"]), int(room["floor"])) if cabin else 0.0
	var fp: Dictionary = _lift_front(scene) if cabin else {}
	var at_door: bool = cabin and pat["room"] == scene and pat["transition"] == null \
		and Vector2(float(pat["x"]) - float(fp["x"]), float(pat["y"]) - float(fp["y"])).length() < LIFT_REACH
	if rush != null:
		if not cabin or scene != rush["scene"] or not same() or not hunting() or pat["state"] != "walk" or float(pat["safety"]) > 0.0:
			pat["doorRush"] = null
			return false
		if open <= 0.0:
			elevator_closed(String(room["host"]), int(room["floor"]))
			return false
		pat["locked"] = true
		pat["lost"] = 0.0
		pat["lastSeen"] = fp
		if at_door and float(pat["warning"]) <= 0.0 and float(pat["afterBlink"]) <= 0.0:
			_emit("kill", {"msg": "它比门快。", "fx": "liftdoor", "source": "liftdoor"})
			_halt = true
			return true
		return false
	if not cabin or open <= 0.0 or pat["state"] != "walk" or pat["transition"] != null or not same() or not hunting() or float(pat["safety"]) > 0.0 or local_quiet():
		return false
	if pat["locked"] and at_door and float(pat["warning"]) <= 0.0 and float(pat["afterBlink"]) <= 0.0:
		_grip("一只手按住了你的头顶。它在点名。")
		return true
	# "Watching you board": it is locked on and just saw you, or the sight line passes the doorway.
	var watching: bool = pat["locked"] and float(pat["lost"]) < 1.0
	if not watching:
		var me_w := Vector2(float(_c.get("x", 0.0)), float(_c.get("y", 0.0)))
		var loc: Variant = elevator.local(scene, Vector2(float(pat["x"]), float(pat["y"])))
		var me: Variant = elevator.local(scene, me_w)
		if loc == null or me == null or loc.x < 0.6 or me_w.distance_to(Vector2(float(pat["x"]), float(pat["y"]))) > sight_range():
			return false
		var through := true
		for a0: float in [ElevatorModule.GEO["landing"], ElevatorModule.GEO["car"]]:
			if me.x >= a0:
				continue
			var t: float = (a0 - loc.x) / (me.x - loc.x)
			if absf(loc.y + t * (me.y - loc.y)) >= float(ElevatorModule.GEO["half"]) - 0.05:
				through = false
		if not through or not nav.los(position(), fp):
			return false
	var pts := nav.path(position(), fp)
	var dist: float = nav.length(pts) if not pts.is_empty() else Vector2(float(pat["x"]) - float(fp["x"]), float(pat["y"]) - float(fp["y"])).length()
	var eta := maxf(0.0, dist - LIFT_REACH) / chase_speed()
	if not pat["locked"]:
		if not _try_lock():
			return false
	pat["lost"] = 0.0
	pat["lastSeen"] = fp
	_frame_path = {}
	if eta >= LIFT_RUSH_MIN:
		pat["doorRush"] = {"host": room["host"], "floor": room["floor"], "scene": scene, "x": fp["x"], "y": fp["y"], "eta": eta}
		pat["warning"] = maxf(float(pat["warning"]), minf(3.6, eta))
		pat["near"] = true
		_emit("notice", {"text": "〔门外 · 正在靠近〕脚步加快。", "keep": true})
	return false


# ---- hiding in lockers (patrol.js) ----

## Pose of the body inside the locker cell (old world units) and what the patroller makes of it.
func hide_in(c: int, r: int) -> Dictionary:
	var room: Dictionary = _rooms[_player_scene()]
	hide["seen"] = pat["state"] == "walk" and sees() and hunting()
	if hide["seen"]:
		observe_locker(c, r)
	hide["on"] = true
	hide["c"] = c
	hide["r"] = r
	hide["t"] = 0.0
	hide["near"] = false
	_emit("notice", {"text": "我：我钻进了柜子。……它看见了。脚步声没有停，正朝这边来。" if hide["seen"] else "我：我钻进储物柜，把门带上。铁皮上一排缝，外面的光一条一条的。"})
	return {"x": float(room["ox"]) + (c + 0.5) * float(room["tw"]), "y": float(room["oy"]) + (r + 0.62) * float(room["th"]), "ang": PI * 0.5}


func hide_out() -> Dictionary:
	var ok: bool = bool(hide["on"]) and bool(hide["near"]) and not bool(hide["seen"]) and not bool(pat["locked"])
	var room: Variant = _rooms.get(_player_scene())
	hide["on"] = false
	hide["near"] = false
	_emit("notice", {"text": "我：我推开柜门出来。"})
	if room == null:
		return {"dodged": ok}
	var f := _locker_front(_player_scene(), int(hide["c"]), int(hide["r"]))
	return {"x": f.x, "y": f.y, "dodged": ok}


## It saw the player enter: it remembers the locker for its next visit to this scene.
func observe_locker(c: int, r: int) -> void:
	var f := _locker_front(_player_scene(), c, r)
	_remember(PatrolNav.point(_player_scene(), f.x, f.y, float(_c.get("fy", 0.0))))
	pat["lockerMemory"][_player_scene()] = {"c": c, "r": r, "cycle": -1}
	_frame_path = {}


## Leaving a scene while locked on and seen: only the far end of the exit becomes known.
func left_scene(from: String, to: String) -> void:
	if to=="lift_dream" and elevator!=null and not elevator.ride.is_empty():
		pat["mazeGateway"]={"host":elevator.ride["host"],"origin":int(elevator.ride["origin"])}
	if pat["locked"] and not pat["permanent"] and sees() and from != to and pat["room"] == from:
		var room: Dictionary = _rooms.get(to, {})
		var dorm: bool = bool(_c.get("night", false)) and room.get("host") in CampusSpace.DORM_HOSTS
		var p := nav.observed_exit(from, to, player_point(), dorm)
		if not p.is_empty():
			_remember(p)
	_frame_path = {}


# ---- the simulation step (world.js step) ----

func _step(dt: float) -> void:
	var new_region: Variant = region()
	if new_region != pat["lastRegion"]:
		pat["lastRegion"] = new_region
		if new_region != null:
			_enqueue(String(new_region))
	var protected_slice := float(pat["safety"]) > 0.0 or float(pat["warning"]) > 0.0
	pat["safety"] = maxf(0.0, float(pat["safety"]) - dt)
	pat["afterBlink"] = maxf(0.0, float(pat["afterBlink"]) - dt)
	if pat["sense"] != null:
		pat["sense"]["remaining"] = float(pat["sense"]["remaining"]) - dt
		if float(pat["sense"]["remaining"]) <= 0.0:
			pat["sense"] = null
			pat["rejoin"] = true
			_frame_path = {}
	if pat["state"] == "idle":
		pat["respawn"] = maxf(0.0, float(pat["respawn"]) - dt)
		if float(pat["respawn"]) <= 1e-7:
			_put(spawn())
			pat["state"] = "walk"
			pat["behavior"] = "return"
			pat["afterBlink"] = 0.22
			pat["blinkCD"] = TRAVEL_CD
			pat["near"] = false
		return
	var approaching := approach()
	if not approaching.is_empty() and float(approaching["distance"]) < 190.0 and not pat["near"]:
		pat["near"] = true
		pat["warning"] = 3.6
	if approaching.is_empty() or float(approaching["distance"]) > 220.0:
		pat["near"] = false
	if hide["on"] and pat["near"]:
		hide["near"] = true
	pat["warning"] = maxf(0.0, float(pat["warning"]) - dt)
	var blink_request := _nightmare_step(dt, protected_slice)
	var tr: Variant = pat["transition"]
	if tr != null:
		if pat["locked"]:
			pat["lost"] = float(pat["lost"]) + dt
			if float(pat["lost"]) > 2.5:
				_lose_sight()
		if float(pat["search"]) > 0.0:
			_search_step(dt, _search_goal())
		tr["remaining"] = maxf(0.0, float(tr["remaining"]) - dt)
		if float(tr["remaining"]) <= 1e-8:
			_put(tr["to"])
			pat["transition"] = null
			pat["afterBlink"] = 0.22
			_frame_path = {}
		return
	var d := distance()
	var visible := sees()
	if visible and _c.get("diff") == "hard" and not _c.get("cooperative", false):
		pat["nightmare"]["sightings"][NightmarePatrol.SELF] = player_point()
	var cabinet := locker_target()
	var known_cabinet := not cabinet.is_empty() and nav.los(position(), cabinet)
	# Only the scene with the inspection waits; a far permanent chaser keeps walking.
	if local_quiet():
		pat["doorRush"] = null
		pat["lock"] = 0.0
		red = 0.0
		return
	if not hunting():
		if pat["locked"]:
			_lose_sight()
		elif float(pat["search"]) <= 0.0:
			_clear_chase()
		pat["lock"] = 0.0
	if _lift_door():
		return
	var hostile := hunting() and float(pat["safety"]) <= 0.0
	if hostile and (visible or known_cabinet):
		_remember(cabinet if known_cabinet else player_point())
		pat["lost"] = 0.0
		if float(pat["warning"]) <= 0.0 and (known_cabinet or d <= lock_range()):
			pat["lock"] = minf(1.0, float(pat["lock"]) + dt * (2.2 if d < 60.0 else 1.1) * _pack_visibility() / float(ALERT[alert_level()]["lock_time"]))
			if not pat["locked"] and float(pat["lock"]) >= 1.0:
				if not _try_lock():
					return
		elif not pat["locked"]:
			pat["lock"] = maxf(0.0, float(pat["lock"]) - dt)
	elif pat["locked"]:
		pat["lost"] = float(pat["lost"]) + dt
		if float(pat["lost"]) > 2.5:
			_lose_sight()
	elif not pat["locked"]:
		pat["lock"] = maxf(0.0, float(pat["lock"]) - dt)
	var goal := _target()
	pat["blinkCD"] = maxf(0.0, float(pat["blinkCD"]) - dt)
	if float(pat["safety"]) <= 0.0:
		var pursuing := chasing()
		var teleported := blink_request and _nightmare_blink(goal, pursuing)
		var arrived := not teleported and _navigate(goal, movement_speed(pursuing) * dt)
		if arrived and (pat["behavior"] == "patrol" or pat["behavior"] == "return"):
			pat["behavior"] = "patrol"
			pat["routeIndex"] = int(pat["routeIndex"]) + 1
			if int(pat["routeIndex"]) >= route_nodes.size():
				pat["routeIndex"] = 1
				pat["cycle"] = int(pat["cycle"]) + 1
			_frame_path = {}
	var at_goal: bool = not goal.is_empty() and pat["room"] == goal["scene"] and _dist3(position(), goal) < 6.0
	if float(pat["search"]) > 0.0:
		_search_step(dt, goal)
	elif at_goal and not pat["permanent"] and not pat["locked"] and float(pat["search"]) <= 0.0:
		var sig: Variant = pat["wirelessSignal"]
		if sig != null:
			if float(pat["warning"]) <= 0.0:
				sig["remaining"] = float(sig["remaining"]) - dt
			if float(sig["remaining"]) <= 1e-7:
				pat["wirelessSignal"] = null
				pat["rejoin"] = true
				_frame_path = {}
		elif pat["sense"] != null and goal == pat["sense"]["point"]:
			pat["sense"]["remaining"] = minf(float(pat["sense"]["remaining"]), 3.0)
		elif pat["investigation"] != null:
			pat["investigation"]["remaining"] = float(pat["investigation"]["remaining"]) - dt
		elif pat["memoryVisit"] != null:
			pat["memoryVisit"]["remaining"] = float(pat["memoryVisit"]["remaining"]) - dt
	if pat["investigation"] != null and float(pat["investigation"]["remaining"]) <= 0.0:
		pat["investigation"] = null
		pat["rejoin"] = true
		_frame_path = {}
	if pat["memoryVisit"] != null and float(pat["memoryVisit"]["remaining"]) <= 0.0:
		pat["memoryVisit"] = null
		pat["rejoin"] = true
		_frame_path = {}
	if pat["doorRush"] == null and pat["locked"] and hostile and float(pat["afterBlink"]) <= 0.0 and distance() < CATCH \
			and (sees() or (not cabinet.is_empty() and nav.los(position(), cabinet))) and float(pat["warning"]) <= 0.0:
		_grip("柜门被拉开了。它一直知道你在这里。" if hide["on"] else "一只手按住了你的头顶。它在点名。")


func _visuals() -> void:
	if pat["state"] == "idle":
		var sp := spawn()
		var audible: bool = sp["scene"] == _player_scene() and float(pat["respawn"]) <= 3.6 and nav.length(nav.path(player_point(), sp)) < 190.0
		var rt := fposmod(3.6 - float(pat["respawn"]), 1.8)
		flick = 0.7 if audible and (rt < 0.15 or (rt > 0.3 and rt < 0.45) or (rt > 0.75 and rt < 1.25)) else 0.0
		red = 0.0
		return
	var metric := approach()
	var near: bool = not metric.is_empty() and float(metric["distance"]) < hear_distance() and pat["state"] == "walk"
	red = 1.0 if local_chase() else 0.0
	var p := fposmod(3.6 - float(pat["warning"]), 1.8)
	flick = 0.7 if near and float(pat["warning"]) > 0.0 and (p < 0.15 or (p > 0.3 and p < 0.45) or (p > 0.75 and p < 1.25)) else 0.0


## One simulation slice of at most 0.1 s per step, as the old tick did.
func tick(dt: float) -> void:
	if not (dt > 0.0) or bool(_c.get("dead", false)) or not bool(_c.get("playing", true)):
		return
	_halt = false
	var left := dt
	var guard := 0
	while left > 1e-8 and not _halt and guard < 64:
		guard += 1
		var n := minf(left, 0.1)
		if pat["state"] == "idle" and float(pat["respawn"]) > 0.0:
			n = minf(n, float(pat["respawn"]))
		_step(n)
		left -= n
	_visuals()


## Whether the figure should be drawn in the player's scene, and where (scene metres).
func figure_visible() -> bool:
	return pat["state"] == "walk" and pat["room"] == _player_scene() and pat["transition"] == null


## Presentation follows the same observations and route as the AI, never a hidden player's pose.
func look_point() -> Dictionary:
	var here := position()
	var seen: Variant = pat["lastSeen"]
	if pat["locked"] and seen != null and seen["scene"] == here["scene"]:
		return seen
	var plan: Dictionary = pat["searchPlan"]
	var watching: bool = not plan.is_empty() and plan["arrived"] and float(plan["wait"]) > 0.0
	if not watching:
		for point: Dictionary in _frame_path.get("points", []):
			if point["scene"] == here["scene"] and _dist3(here, point) > 1.0:
				return point
	var heading := Vector2(float(pat["heading"][0]), float(pat["heading"][1]))
	var angle := heading.angle() if heading.length_squared() > 0.0 else 0.0
	if watching:
		angle += sin(float(plan["wait"]) * 2.0) * 0.9
	var delta := Vector2.from_angle(angle) * 9.0
	return PatrolNav.point(here["scene"], float(here["x"]) + delta.x, float(here["y"]) + delta.y, float(here["fy"]))


func location_label() -> String:
	if pat["state"] == "idle":
		return "信号暂不可用"
	var tr: Variant = pat["transition"]
	if tr != null:
		var a: Variant = _rooms.get(tr["from"]["scene"])
		var b: Variant = _rooms.get(tr["to"]["scene"])
		if tr["kind"] == "stairs" and a != null and b != null:
			return "楼梯／%dF→%dF" % [int(a["floor"]), int(b["floor"])]
		if tr["kind"] == "bridge":
			return ("连廊①" if (a != null and a["host"] == "c1") or (b != null and b["host"] == "c1") else "连廊②") + "／2F"
		return "连接通道"
	if pat["room"] == "out":
		return "校园室外"
	var room: Variant = _rooms.get(pat["room"])
	if room == null:
		return "信号暂不可用"
	var names := {"admin": "行政楼", "teach": "教学楼", "lab": "实验楼", "c1": "连廊①", "c2": "连廊②", "dream": "未知区域", "garw": "地下车库", "bell": "钟楼", "dormN": "北宿舍", "dormS": "南宿舍", "dormSpine": "宿舍东廊", "tunnel": "隧道"}
	return "%s／%dF" % [names.get(room["host"], room["name"]), int(room.get("floor", 1)) if room.get("floor") != null else 1]
