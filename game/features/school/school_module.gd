class_name SchoolModule
extends FeatureModule
## The school day and the player's stats, ported from the Web version (reference wd-fz.github.io@0bf508a):
## systems.js (clockTick, advanceGameTime, NEED_RULE, sanTick, violTick, ttTick, settleSan),
## domain/player-stats.js (StatRules), input.js stamina, campus-pressure.js, interact.js sitDown,
## world.js leaveSeat (stand positions exported per seat), ui/hud.js place/period text.
##
## Deaths (SAN 0, assimilation 100) are requested through `take_deaths()` and resolved by the
## story module (story.js kill). Not ported yet: anomalies,
## patrol threats and talents.

const STATE_VERSION := 1
const STAMINA_DEFAULTS := {"back": 30, "run": 8, "rest": 12}
const EXHAUSTED := 6.0
const TT_CFG := {"seat": 0.26, "dorm": 0.22, "decay": 0.6}
const TT_LINES := [
	"我：最近睡得挺好。铃一响就醒，不用闹钟。醒的时候，我已经坐在位子上了。",
	"我：课表不用看了。我知道下一节是什么。我还知道下下节、下下下节。",
	"我：……今天几号来着？黑板右上角的日期，我从来没见它变过。",
	"我：走廊里的人走得真整齐。我低头看了一眼——我的脚也在跟着拍子。",
	"我：座位表上，我的名字在哪一格？……哪一格都是我的名字。",
	"我：我好像一直都在这里。在我转来之前，就在这里。",
]
const TT_SEAT := {
	3: "我：我还没开口，已经听见自己的声音应了一声。我摸了摸喉咙。",
	4: "我：我把手从桌上拿开，窗里映出的袖口还趴着。老师朝那截袖口点了点头。",
}
const FIELD_IDS := ["field", "courtA", "courtB", "courtC", "court2", "courtEast", "bad2", "bad3"]
const START_TSEC := 700.0
signal sanity_lost
## inspection.js INSPECT_CONFIG.
const INSPECT := {"times": [770.0, 1070.0], "warning_seconds": 60.0, "late_limit": 3.0, "duration": 8.0, "move_every": 1.0,
	"move_violation": 2.0, "gaze_san": 2.0, "good_san": 3.0, "bad_san": 8.0, "good_violation": 8.0, "bad_violation": 10.0, "assimilation": 3.0}

var _rooms: Dictionary = {}
var _outside: Dictionary = {}
var _campus: Dictionary = {}
var _kid: WudaKidModule

var tsec := START_TSEC
var day := 1
var _san := 100.0
var san: float:
	get: return _san
	set(value):
		var lost := clampf(_san, 0.0, 100.0) - clampf(value, 0.0, 100.0)
		_san = value
		if lost > 0.000001: sanity_lost.emit()
var viol := 0.0
var tt := 0.0
var stam := 100.0
var tired := false
var seated := false
var seat_id := ""
var wrong := false
var tt_tier := 0
var pressure_clock := START_TSEC
var pressure_seen := 0
var viol_full := false
var _deaths: Array = []
## Inspection state (RT.inspection) and the outing permit it grants (RT.outing).
var inspection := {}
var seat_card := RollcallCard.new()
var outing := {}
## Attendance duties (attendance.js): a registered outing promises attendance at the next check.
var duties := {"seq": 0, "list": [], "processed": {}}
var _events: Array = []
var active_seconds := 0.0
var _warn_times: Array = []
var _notices: PackedStringArray = []
var _seat_cache: Dictionary = {}


var _inventory: InventoryModule


func _init(rooms: Dictionary = {}, outside: Dictionary = {}, campus: Dictionary = {}, kid: WudaKidModule = null, inventory: InventoryModule = null) -> void:
	_rooms = rooms
	_outside = outside
	_campus = campus
	_kid = kid
	_inventory = inventory


func module_id() -> StringName:
	return &"school.day"


func state_version() -> int:
	return STATE_VERSION


func reset() -> void:
	danger_seen = {}
	tt_hold_until = 0.0
	exam = false
	exam_cur = null
	exam_seat = 0.0
	exam_tot = 0.0
	leave_until = 0.0
	tsec = START_TSEC
	day = 1
	_san = 100.0
	viol = 0.0
	tt = 0.0
	stam = 100.0
	tired = false
	seated = false
	seat_id = ""
	wrong = false
	tt_tier = 0
	pressure_clock = START_TSEC
	pressure_seen = 0
	viol_full = false
	_deaths = []
	_notices = PackedStringArray()
	inspection = {"seen": {}, "warned": {}, "queue": [], "current": {}, "settled": {}, "calm": 0.0, "calm_room": ""}
	seat_card.restore({})
	outing = {}
	duties = {"seq": 0, "list": [], "processed": {}}
	_events = []
	active_seconds = 0.0


func capture() -> Dictionary:
	return {"tsec": tsec, "day": day, "san": san, "viol": viol, "tt": tt, "stam": stam, "tired": tired,
		"seated": seated, "seat_id": seat_id, "tt_tier": tt_tier, "pressure_clock": pressure_clock,
		"pressure_seen": pressure_seen, "viol_full": viol_full,
		"danger_seen": danger_seen.duplicate(), "tt_hold_until": tt_hold_until, "exam": exam, "exam_cur": exam_cur, "exam_seat": exam_seat, "exam_tot": exam_tot, "leave_until": leave_until, "inspection": inspection.duplicate(true), "seat_card": seat_card.capture(), "outing": outing.duplicate(true), "duties": duties.duplicate(true), "active_seconds": active_seconds}


func validate(data: Dictionary) -> String:
	if not SaveSchema.number_in(data.get("tsec"), 0, 1500) or not SaveSchema.is_integer(data.get("day"), 1, 100000):
		return "时间无效"
	for key: String in ["san", "viol", "tt"]:
		if not SaveSchema.number_in(data.get(key), 0, 100):
			return "数值无效：%s" % key
	if not SaveSchema.number_in(data.get("stam"), 0, 100) or not data.get("tired") is bool or not data.get("seated") is bool:
		return "体力或座位无效"
	if not data.get("seat_id") is String or (data["seated"] and _seat(String(data["seat_id"])).is_empty()):
		return "座位无效"
	if not SaveSchema.number_in(data.get("pressure_clock"), 0, 1e9) or not SaveSchema.is_integer(data.get("pressure_seen"), 0, 5):
		return "校园压力无效"
	var ins: Variant = data.get("inspection", {})
	if not ins is Dictionary or not ins.get("queue", []) is Array or not ins.get("seen", {}) is Dictionary:
		return "检查状态无效"
	if not ins.get("current", {}) is Dictionary:
		return "检查状态无效"
	for item: Variant in ins.get("queue", []) + ([] if ins.get("current", {}).is_empty() else [ins["current"]]):
		if not item is Dictionary or not SaveSchema.is_integer(item.get("day"),1,100000) or not SaveSchema.is_integer(item.get("slot"),0,INSPECT["times"].size()-1):
			return "检查日期无效"
	var current: Dictionary = ins.get("current", {})
	if not RollcallCard.valid(data.get("seat_card", {})): return "座位名牌记录无效"
	if not current.is_empty():
		for k: String in ["t","look","move"]:
			if not SaveSchema.number_in(current.get(k),0,SaveSchema.MAX_SECONDS):
				return "检查计时无效"
		if not current.get("room") is String or not current.get("compliant") is bool or not current.get("points") is Array:
			return "检查现场无效"
		if not current.get("proxy", false) is bool: return "代答记录无效"
		if current.get("proxy", false):
			var id := "%d:%d" % [int(current["day"]), int(current["slot"])]
			if data.get("seat_card", {}).get("answered", "") != id or current["compliant"] or not current["points"].is_empty():
				return "代答与现场不符"
		for xy: Variant in current["points"]:
			if not xy is Array or xy.size()!=2 or not SaveSchema.number_in(xy[0],-1e7,1e7) or not SaveSchema.number_in(xy[1],-1e7,1e7):
				return "检查人影的位置无效"
	if not data.get("outing", {}) is Dictionary:
		return "外出登记无效"
	var d: Variant = data.get("duties", {"seq": 0, "list": [], "processed": {}})
	if not d is Dictionary or not d.get("list", []) is Array or not d.get("processed", {}) is Dictionary or not SaveSchema.is_integer(d.get("seq", 0), 0, 1000000000):
		return "到场责任无效"
	for duty: Variant in d.get("list", []):
		if not duty is Dictionary or not String(duty.get("targetCheckId", "")).contains(":") or not String(duty.get("status", "")) in ["pending", "fulfilled", "absent", "excused"]:
			return "到场责任条目无效"
	return ""


func restore(data: Dictionary) -> void:
	danger_seen = (data.get("danger_seen", {}) as Dictionary).duplicate() if data.get("danger_seen") is Dictionary else {}
	exam = bool(data.get("exam", false))
	tt_hold_until = maxf(0.0, float(data.get("tt_hold_until", 0.0)))
	# Web and JSON store the period start as a number; earlier native saves accepted a string.
	var period: Variant = data.get("exam_cur")
	exam_cur = null
	if period is int or period is float or (period is String and period.is_valid_int()):
		exam_cur = int(period)
	exam_seat = maxf(0.0, float(data.get("exam_seat", 0.0)))
	exam_tot = maxf(0.0, float(data.get("exam_tot", 0.0)))
	leave_until = maxf(0.0, float(data.get("leave_until", 0.0)))
	tsec = float(data["tsec"])
	day = int(data["day"])
	_san = float(data["san"])
	viol = float(data["viol"])
	tt = float(data["tt"])
	stam = float(data["stam"])
	tired = bool(data["tired"])
	seated = bool(data["seated"])
	seat_id = String(data["seat_id"])
	tt_tier = int(data.get("tt_tier", 0))
	pressure_clock = float(data["pressure_clock"])
	pressure_seen = int(data["pressure_seen"])
	viol_full = bool(data.get("viol_full", false))
	_deaths = []
	inspection = {"seen": {}, "warned": {}, "queue": [], "current": {}, "settled": {}, "calm": 0.0}
	inspection.merge(data.get("inspection", {}).duplicate(true), true)
	seat_card.restore(data.get("seat_card", {}))
	if not data.get("seat_card", {}).has("present_slot"):
		var latest := -1
		for stamp: String in inspection["settled"]:
			if inspection["settled"][stamp] != "present" or not RollcallCard.valid_slot(stamp): continue
			var order := stamp.get_slice(":", 0).to_int() * 2 + stamp.get_slice(":", 1).to_int()
			if order > latest:
				latest = order
				seat_card.attended(stamp)
	for item: Dictionary in inspection["queue"]:
		item["day"] = int(item["day"])
		item["slot"] = int(item["slot"])
	var cur: Dictionary = inspection["current"]
	if not cur.is_empty():
		cur["day"] = int(cur["day"])
		cur["slot"] = int(cur["slot"])
	outing = data.get("outing", {}).duplicate(true)
	duties = {"seq": 0, "list": [], "processed": {}}
	duties.merge(data.get("duties", {}).duplicate(true), true)
	duties["seq"] = int(duties["seq"])
	active_seconds = float(data.get("active_seconds", 0.0))
	_events = []
	inspection["calm_room"] = String(inspection.get("calm_room", ""))
	# attendance.js restore: pending duties whose check never ran and is long past roll forward.
	for duty: Dictionary in duties["list"]:
		if duty["status"] != "pending":
			continue
		var parts := String(duty["targetCheckId"]).split(":")
		var item := {"day": int(parts[0]), "slot": int(parts[1])}
		var running: Dictionary = inspection["current"]
		var exists: bool = (not running.is_empty() and int(running["day"]) == item["day"] and int(running["slot"]) == item["slot"])
		for q: Dictionary in inspection["queue"]:
			exists = exists or (int(q["day"]) == item["day"] and int(q["slot"]) == item["slot"])
		if not exists and _check_clock(item["day"], item["slot"]) < game_clock():
			_duty_cancel(item)


func take_notices() -> PackedStringArray:
	var out := _notices
	_notices = PackedStringArray()
	return out


func _say(text: String) -> void:
	_notices.append(text)


# ---- stats (StatRules) ----

static func stamina_max_for(value: float) -> float:
	return 40.0 + 0.6 * clampf(value, 0.0, 100.0)


func stamina_max() -> float:
	return stamina_max_for(san)


## Both the player and the LAN host settle injury after the stamina tick.
## Low SAN plus an injury can put a full recovery below the usual threshold.
## Severe injuries still prevent sprinting independently through BodyModule.
func apply_injury_cap(drop: float) -> void:
	var cap := maxf(0.0, stamina_max() - drop)
	stam = clampf(stam, 0.0, cap)
	if tired and stam >= cap and cap > EXHAUSTED:
		var cfg: Dictionary = _campus.get("stamina", STAMINA_DEFAULTS)
		if cap < float(cfg["back"]): tired = false


func _perk_factor(delta: float) -> float:
	return _kid.factor(delta) if _kid != null else 1.0


func vital_drain_mul() -> float:
	return _perk_factor(-0.2)


func vital_recovery_mul() -> float:
	return _perk_factor(0.2)


static func sanity_stage(value: float) -> int:
	return 0 if value > 60 else (1 if value > 30 else (2 if value > 12 else 3))


func change_san(amount: float, minimum: float = -INF, maximum: float = INF) -> void:
	var multiplier := vital_recovery_mul() if amount > 0.0 else vital_drain_mul()
	san = clampf(san + amount * multiplier, minimum, maximum)


func change_stamina(amount: float) -> void:
	var multiplier := vital_recovery_mul() if amount > 0.0 else vital_drain_mul()
	stam = clampf(stam + amount * multiplier, 0.0, stamina_max())


func change_assimilation(amount: float, maximum: float = 100.0) -> void:
	tt = clampf(tt + amount * (vital_drain_mul() if amount > 0.0 else 1.0), 0.0, maximum)


func _settle_san() -> void:
	san = clampf(san, 0.0, 100.0)
	stam = clampf(stam, 0.0, stamina_max())
	if san <= 0.0 and not _requested("san"):
		_deaths.append({"msg": "我努力想起自己的名字。最后一个字也消失了。", "fx": "vignette", "source": "san"})


func _add_violation(amount: float, exempt: bool) -> void:
	if amount > 0.0 and exempt:
		return
	if amount > 0.0 and pack_exposed():
		amount *= InventoryModule.PACK_VIOLATION_GAIN
	viol = clampf(viol + amount * (vital_drain_mul() if amount > 0.0 else 1.0), 0.0, 100.0)


func pack_exposed() -> bool:
	return _inventory != null and _inventory.exposed_pack() and not on_leave()


# ---- places ----

func _room(world_id: String) -> Variant:
	return _rooms.get(world_id)


func _seat(id: String) -> Dictionary:
	if _seat_cache.has(id):
		return _seat_cache[id]
	var parts := id.split(":")
	if parts.size() != 3 or not _rooms.has(parts[0]):
		return {}
	for s: Dictionary in _rooms[parts[0]].get("seats", []):
		if s["seat_id"] == id:
			_seat_cache[id] = s
			return s
	return {}


## Room composition assigns a different existing seat without changing single-player data.
func assign_own_seat(id: String) -> bool:
	var seat := _seat(id)
	if seat.is_empty():
		var parts := id.split(":")
		if parts.size() != 3 or parts[0] != "teach1" or not parts[1].is_valid_int() or not parts[2].is_valid_int(): return false
		var c := int(parts[1])
		if c < 49 or c > 51 or int(parts[2]) != 11: return false
		var anchor := _seat("teach1:48:11")
		if anchor.is_empty(): return false
		seat = anchor.duplicate(true)
		seat["c"] = c
		seat["seat_id"] = id
		var dx := (c - 48) * float(_rooms["teach1"]["tw"])
		for kind: String in ["seated", "stand"]:
			seat[kind]["x"] = float(seat[kind]["x"]) + dx
			seat[kind]["scene_x"] = float(seat[kind]["scene_x"]) + dx * CampusGeometry.U2M
		_rooms = _rooms.duplicate()
		_rooms["teach1"] = _rooms["teach1"].duplicate()
		_rooms["teach1"]["seats"] = _rooms["teach1"]["seats"].duplicate()
		_rooms["teach1"]["seats"].append(seat)
		_seat_cache[id] = seat
	if _campus.get("own_seat", {}).get("seatId") != id:
		_campus = _campus.duplicate()
		_campus["own_seat"] = {"room": id.get_slice(":", 0), "seatId": id}
	return true


func in_classroom_here(world_id: String, w: Vector2) -> bool:
	var r: Variant = _room(world_id)
	if r == null or r["host"] != "teach" or r.get("floor") == null or int(r["floor"]) < 1 or int(r["floor"]) > 5 or r["flags"].get("stairwell", false):
		return false
	var row := int(floor((w.y - float(r["oy"])) / float(r["th"])))
	var rows: Array = _campus.get("classroom_rows", [7, 14])
	return row >= int(rows[0]) and row <= int(rows[1])


func in_dorm(world_id: String) -> bool:
	var r: Variant = _room(world_id)
	return r != null and r["host"] in CampusSpace.DORM_HOSTS


func on_field(world_id: String, w: Vector2) -> bool:
	if world_id != "out":
		return false
	var sc := float(_campus.get("SC", 2.0))
	var m := w / sc
	for o: Dictionary in _outside.get("objects", []):
		if o["id"] in FIELD_IDS and m.x > float(o["x"]) - 6 and m.x < float(o["x"]) + float(o["w"]) + 6 and m.y > float(o["y"]) - 6 and m.y < float(o["y"]) + float(o["h"]) + 6:
			return true
	return false


## ClassroomLayout.atOwn: seated on the own seat, within 1.5 units of its anchor.
func at_my_seat(world_id: String, w: Vector2) -> bool:
	var own: Dictionary = _campus.get("own_seat", {})
	if not seated or seat_id != String(own.get("seatId", "")) or world_id != String(own.get("room", "")):
		return false
	var s := _seat(seat_id)
	return not s.is_empty() and w.distance_to(Vector2(s["seated"]["x"], s["seated"]["y"])) <= 1.5


func place_name(world_id: String, height: float, world_position: Vector2 = Vector2.INF) -> String:
	if world_id == "out":
		return "武大附中 · 操场" if world_position.is_finite() and on_field(world_id, world_position) else "武大附中 · 校园"
	var r: Variant = _room(world_id)
	if r == null:
		return "武大附中"
	if r["flags"].get("stairwell", false):
		var rise := 3.2
		for s: Dictionary in _campus.get("stair_layout", []):
			if s["id"] == world_id:
				rise = float(s["rise"])
		return "武大附中 · %s · %dF 附近" % [r["name"], int(floor(height / rise)) + 1]
	return "武大附中 · " + String(r["name"])


## ui/hud.js period line (leave, exam, outing, inspection and patrol parts wait for their systems).
func period_text(frozen: bool) -> String:
	if frozen:
		return "???"
	if inspection.get("current", {}).get("proxy", false): return "点名中 · 教室里有人替我应声"
	if inspection_active():
		return "学生会检查 · 进行中"
	if inspection_upcoming():
		if not seat_card.armed.is_empty(): return "集合将至 · 桌上留着我的名牌"
		return "集合将至 · 请坐回自己的座位"
	if permit():
		return "外出登记 · " + return_label()
	var p := SchoolClock.period_at(tsec)
	var where := "可探索，留意巡察" if p[3] in ["教室", "操场"] else SchoolClock.need_where(tsec)
	return "%s · %s" % [p[2], where]


func period_class(frozen: bool) -> String:
	if frozen:
		return "ok"
	if inspection_upcoming() or wrong:
		return "warn"
	return "leave" if permit() else "ok"


## Watch talent or item (Talent.capability('clock')); neither is ported, so time is unknown.
func clock_text(has_clock: bool) -> String:
	return SchoolClock.fmt_clock(tsec) if has_clock else "时间不明"


# ---- seats (interact.js sitDown / world.js leaveSeat) ----

func sit(world_id: String, c: int, r: int) -> Dictionary:
	var id := "%s:%d:%d" % [world_id, c, r]
	var s := _seat(id)
	if s.is_empty():
		return {}
	seated = true
	seat_id = id
	var own: Dictionary = _campus.get("own_seat", {})
	var text := "我坐下了。这是我自己的位子。" if id == String(own.get("seatId", "")) else "我坐下了。这个位子不是我的。"
	return {"notice": text, "pose": _pose_of(s["seated"])}


## A restored or scripted placement can move the player away from the chair.
## Release that seat in place; using its stand pose would teleport the player back.
func reconcile_seat(world_id: String, pose: Dictionary) -> bool:
	if not seated: return false
	var seat := _seat(seat_id)
	var p: Array = pose["position"]
	if not seat.is_empty() and world_id == seat_id.get_slice(":", 0):
		var anchor: Dictionary = seat.seated
		if Vector3(p[0], p[1], p[2]).distance_to(Vector3(anchor.scene_x, .05, anchor.scene_z)) <= .25:
			return true
	seated = false
	seat_id = ""
	return false


func seated_anchor(standing: bool = false) -> Dictionary:
	var seat := _seat(seat_id) if seated else {}
	return {} if seat.is_empty() else _pose_of(seat.stand if standing else seat.seated)


func stand_up() -> Dictionary:
	if not seated:
		return {}
	var s := _seat(seat_id)
	seated = false
	seat_id = ""
	return {} if s.is_empty() else {"pose": _pose_of(s["stand"])}


func start_seated(world_id: String) -> Dictionary:
	var own: Dictionary = _campus.get("own_seat", {})
	var s := _seat(String(own.get("seatId", "")))
	if s.is_empty() or world_id != String(own.get("room", "")):
		return {}
	seated = true
	seat_id = String(own["seatId"])
	return _pose_of(s["seated"])


static func _pose_of(p: Dictionary) -> Dictionary:
	return {"position": [p["scene_x"], 0.05, p["scene_z"]], "yaw": CampusGeometry.yaw_from_ang(float(p["ang"])), "pitch": 0.0}


# ---- clock ----

func game_clock() -> float:
	return SchoolClock.continuous(day, tsec)


func _observe_pressure() -> void:
	pressure_clock = maxf(pressure_clock, game_clock())


func pressure() -> Dictionary:
	return SchoolClock.pressure(_campus.get("pressure_curve", [{"clock": 0, "anomaly": 1, "danger": 1, "passive": 1, "rest": 1}]), pressure_clock)


func advance_game_time(minutes: float, dawn: float = SchoolClock.DAY_START) -> void:
	_observe_pressure()
	var remaining := maxf(0.0, minutes)
	while remaining > 0.0 or (dawn != SchoolClock.DAY_START and tsec >= SchoolClock.DAY_END):
		var slice := SchoolClock.forward_slice(tsec, day, remaining, dawn)
		var before := float(slice["from"])
		tsec = float(slice["to"])
		if exam and before < SchoolClock.LIGHTS_OUT and tsec >= SchoolClock.LIGHTS_OUT:
			exam_end()
			_say("我：熄灯了。今天的考试结束了。")
		_inspection_cross(day, before, tsec)
		remaining = float(slice["remaining"])
		if int(slice["day"]) != day:
			day = int(slice["day"])
			if day == 2:
				_say("我：……今天几号来着？我想不起来了。")
		if float(slice["time"]) != tsec:
			tsec = float(slice["time"])
		elif float(slice["used"]) <= 0.0:
			break
	_observe_pressure()


## systems.js clockTick: split real seconds across rate boundaries.
func clock_tick(dt: float) -> void:
	var left := maxf(0.0, dt)
	var guard := 0
	while left > 1e-9 and guard < 64:
		guard += 1
		var slice := SchoolClock.real_time_slice(tsec, left, SchoolClock.clock_boundary(tsec), SchoolClock.rate_at(tsec))
		advance_game_time(float(slice["minutes"]))
		if not slice["nudge"]:
			left -= float(slice["seconds"])


# ---- per-step simulation ----

## ctx: world_id, w (world units), height, moving, running, calendar (bool)
func step(dt: float, ctx: Dictionary) -> void:
	if dt <= 0.0 or not is_finite(dt):
		return
	active_seconds += dt
	_stamina(dt, bool(ctx.get("moving", false)), bool(ctx.get("running", false)), bool(ctx.get("snack", false)), bool(ctx.get("hiding", false)), float(ctx.get("weight_recovery", 1.0)))
	change_san(float(ctx.get("pill_san", 0.0)))
	if bool(ctx.get("calendar", true)):
		clock_tick(dt)
	var world_id := String(ctx.get("world_id", ""))
	var w: Vector2 = ctx.get("w", Vector2.ZERO)
	_inspection_tick(dt, ctx)
	var nw := SchoolClock.need_where(tsec)
	_exam_tick(dt, world_id, w)
	_leave_tick()
	_san_tick(dt, nw, world_id, w, ctx)
	_danger_tick(dt, world_id)
	_viol_tick(dt, nw, world_id, w, ctx)
	_tt_tick(dt, nw, world_id)
	_settle_san()
	_pressure_tick()


## Whether Shift may sprint now (input.js: tired below 6 until back to 30).
func can_run(snack: bool = false) -> bool:
	return snack or not tired


## input.js: the snack lets you run while out of breath and running costs nothing.
func _stamina(dt: float, moving: bool, running: bool, snack: bool = false, hiding: bool = false, recovery: float = 1.0) -> void:
	var cfg: Dictionary = _campus.get("stamina", STAMINA_DEFAULTS)
	stam = clampf(stam, 0.0, stamina_max())
	if stam <= EXHAUSTED:
		tired = true
	elif stam >= float(cfg["back"]):
		tired = false
	if not hiding and running and moving:
		if snack: return
		if not tired:
			change_stamina(-float(cfg["run"]) * dt)
			return
	var rest_rate := 11.0 if hiding else float(cfg["rest"])
	change_stamina(rest_rate * dt * recovery)


func _rule_there(nw: String, world_id: String, w: Vector2) -> bool:
	match nw:
		"教室":
			return at_my_seat(world_id, w)
		"宿舍":
			return in_dorm(world_id)
		"操场":
			return on_field(world_id, w)
	return true


## systems.js dangerTick: the garage, the trash room and the night outdoors drain SAN, scaled by the
## campus pressure; each is described once (the first time). The portal tunnel is not ported.
const DANGER_RATE := {"garage": 0.55, "trash": 0.40, "night": 0.30, "tunnel": 0.60}
const DANGER_LINE := {
	"garage": "我：车库里没有灯。只有最里面那盏在闪——闪的节奏，像有人在开关。",
	"trash": "我：食堂后勤间的味道不对。太干净了。像刚刚被人舔过一遍。",
	"tunnel": "我：不想靠近。脚下的黑色黏液像是在呼吸。",
	"night": "我：熄灯了。外面的路灯还亮着，可是它们照不到地面。这种时候还在外面走，是要被记下来的。"}
var danger_seen: Dictionary = {}
## The midnight meal: assimilation does not fall back until this game minute (07:20).
var tt_hold_until := 0.0
## Talent.modifier('danger.garage' / 'danger.night') (the talent module).
var danger_mul: Callable
## Exam mode (systems.js examStart / examTick): the bell rung on the bell tower turns the rest of the day into exams.
var exam := false
var exam_cur: Variant = null
var exam_seat := 0.0
var exam_tot := 0.0
## Leave slip (systems.js useLeave): 180 game minutes of not having to be anywhere.
const LEAVE_MIN := 180.0
var leave_until := 0.0


func danger_at(world_id: String) -> String:
	if world_id == "garage1":
		return "garage"
	if world_id == "trash1":
		return "trash"
	if world_id == "portal_tunnel":
		return "tunnel"
	if world_id == "out" and SchoolClock.is_night(tsec):
		return "night"
	return ""


func exam_start() -> bool:
	if exam: return false
	if SchoolClock.is_night(tsec):
		_say("我：钟声荡出去，很快就被夜吞掉了。整座学校都睡着，没有人回应。")
		return false
	exam = true
	exam_cur = null
	exam_seat = 0.0
	exam_tot = 0.0
	_events.append({"kind": "exam", "phase": "start"})
	_say("我：钟声一圈一圈荡开。过了很久，广播里有人慢慢地念：「今天剩下的课，全部改为考试。请回到自己的座位。」")
	return true


func exam_end() -> void:
	exam = false
	exam_cur = null
	exam_seat = 0.0
	exam_tot = 0.0


func exam_now() -> bool:
	return exam and SchoolClock.need_where(tsec) == "教室"


func _exam_tick(dt: float, world_id: String, w: Vector2) -> void:
	if not exam:
		return
	if SchoolClock.is_night(tsec):
		exam_end()
		_say("我：熄灯了。今天的考试结束了。")
		return
	var p := SchoolClock.period_at(tsec)
	var cur: Variant = p[0] if p[3] == "教室" else null
	if cur != exam_cur:
		if exam_cur != null and exam_tot > 4.0:
			var passed := exam_seat / exam_tot >= 0.7
			_events.append({"kind": "exam", "phase": "paper", "pass": passed, "day": day})
			if passed:
				change_san(15.0)
				_say("我：交卷了。监考的人从我桌上收走卷子，没有看我。……可我记得我写了什么。")
			else:
				_say("我：这一场我没坐住。收上去的卷子里，我那一张只有名字，名字被人画了一个圈。")
		exam_cur = cur
		exam_seat = 0.0
		exam_tot = 0.0
		if cur != null:
			_say("我：铃响了。卷子发下来了，我那张的姓名栏里，已经有人替我写好了名字。" if seated else "我：铃响了。卷子已经发到了每个人桌上，只有我的座位空着。")
	if cur != null:
		exam_tot += dt
		if seated and at_my_seat(world_id, w):
			exam_seat += dt


func leave_minutes() -> float:
	return LEAVE_MIN * _perk_factor(0.15)


func on_leave() -> bool:
	return leave_until > 0.0 and game_clock() < leave_until


func _leave_tick() -> void:
	if leave_until > 0.0 and not on_leave():
		leave_until = 0.0
		_say("我：假条上写的时间到了。接下来要避开巡察，留意集合广播。")


## systems.js useLeave. Returns true when the slip was used (and must be removed from the bag).
func use_leave() -> bool:
	if viol >= 100.0 or viol_full:
		_say("我：违规记满了。班主任看都不会看这张假条。")
		_say("违规已满 · 不能请假")
		return false
	if on_leave():
		_say("我：已经请过假了，还剩 %d 分钟。" % int(ceil(leave_until - game_clock())))
		return false
	leave_until = game_clock() + leave_minutes()
	_say("我：我把日期填上了。字迹和班主任的签名一模一样——好像本来就是我写的。\n请假 %s 分钟 · 可以暂时离开规定地点，避开普通巡察。" % String.num(leave_minutes(), 3))
	return true


func _danger_tick(dt: float, world_id: String) -> void:
	var dg := danger_at(world_id)
	if dg == "":
		return
	var talent_mul: Callable = danger_mul
	var k := float(talent_mul.call(dg)) if talent_mul.is_valid() else 1.0
	change_san(-float(DANGER_RATE[dg]) * k * float(pressure()["danger"]) * dt, 0.0)
	if not danger_seen.has(dg):
		danger_seen[dg] = true
		_say(String(DANGER_LINE[dg]))


func _san_tick(dt: float, nw: String, world_id: String, w: Vector2, ctx: Dictionary) -> void:
	# systems.js sanTick: SAN <= 0 is judged first, before any recovery of this step.
	if san <= 0.0:
		_settle_san()
		return
	if danger_at(world_id) != "" or inspection_active() or bool(ctx.get("patrol_threat", false)) or bool(ctx.get("hiding", false)) or bool(ctx.get("anomaly_active", false)):
		return # no daily recovery during an inspection, a patrol threat or while hiding.
	var gain := dt * float(pressure()["passive"])
	match nw:
		"教室":
			if at_my_seat(world_id, w):
				change_san(0.42 * gain)
		"宿舍":
			if in_dorm(world_id):
				change_san(0.22 * gain)
		"操场":
			if on_field(world_id, w):
				change_san(0.5 * gain)
		_:
			change_san(0.8 * gain)


func _viol_tick(dt: float, nw: String, world_id: String, w: Vector2, ctx: Dictionary) -> void:
	if inspection_active():
		wrong = not in_classroom_here(world_id, w)
		return
	var is_wrong := not _rule_there(nw, world_id, w)
	var in_exam := exam_now()
	if not in_exam and nw in ["教室", "操场"]:
		is_wrong = false
	var mul := (2.4 if in_exam else 1.4) if nw == "教室" else 1.0
	if world_id == "out" and SchoolClock.is_night(tsec):
		mul *= 0.5
	var evening := SchoolClock.evening_activity(tsec)
	var leave := on_leave()
	if evening or leave:
		is_wrong = false
	wrong = is_wrong
	if is_wrong:
		_add_violation(dt * 0.85 * mul, evening or leave)
	else:
		viol = maxf(0.0, viol - dt * 3.2 * vital_recovery_mul())
	viol = clampf(viol, 0.0, 100.0)
	if viol >= 100.0 and not viol_full:
		viol_full = true
		_say("我：走廊那头，班主任看了我一眼，在本子上划了一笔。违规记满了——以后的请假条，他不会再签。")
	elif viol_full and viol < 60.0:
		viol_full = false


func _tt_tick(dt: float, nw: String, world_id: String) -> void:
	if tt >= 100.0:
		_resolve_assimilation()
		return
	if inspection_active():
		return
	if seated and nw == "教室":
		change_assimilation(TT_CFG["seat"] * dt)
	elif in_dorm(world_id) and tsec >= SchoolClock.EVENING:
		change_assimilation(TT_CFG["dorm"] * dt)
	elif game_clock() >= tt_hold_until and not seat_card.outstanding():
		tt = maxf(0.0, tt - TT_CFG["decay"] * dt * vital_recovery_mul())
	tt = clampf(tt, 0.0, 100.0)
	if tt >= 100.0:
		_resolve_assimilation()
		return
	var tier := int(floor(tt / 20.0))
	if tier > 0 and tier != tt_tier:
		tt_tier = tier
		if seated and TT_SEAT.has(tier):
			_say(TT_SEAT[tier])
		elif tier <= 6:
			_say(TT_LINES[tier - 1])


func _resolve_assimilation() -> void:
	if not _requested("assimilation"):
		_deaths.append({"msg": "眼前只剩下教室里那把椅子。坐在上面的身影穿着我的校服，用我的声音答了到。等我自己张口，点名册已经合上了。", "fx": "names", "source": "assimilation"})


func _requested(source: String) -> bool:
	for d: Dictionary in _deaths:
		if d["source"] == source:
			return true
	return false


## addViolation(amount, source): exempt while on leave or at the evening activity.
func add_violation(amount: float) -> void:
	_add_violation(amount, on_leave() or SchoolClock.evening_activity(tsec))


## Inspection.cancel (story.js kill): a running check is dropped without settling.
func cancel_inspection() -> void:
	var cur: Dictionary = inspection["current"]
	if not cur.is_empty():
		_duty_cancel(cur)
	inspection["current"] = {}


## Deaths the rules ran into this step (systems.js settleSan / resolveAssimilation -> kill).
func take_deaths() -> Array:
	var out := _deaths
	_deaths = []
	return out


## story.js survivalReset after a protected death; the assimilation case falls back to 86.
func survive(source: String) -> void:
	san = maxf(san, 45.0)
	viol = minf(viol, 40.0)
	if source == "assimilation":
		tt = 86.0
		tt_tier = 4
	_settle_san()


## story.js dreamWake: back to 11:40 on the own seat; the day, bag and found things stay.
func dream_wake_reset() -> void:
	outing = {}
	duties = {"seq": 0, "list": [], "processed": {}}
	tsec = START_TSEC
	san = 78.0
	viol = 0.0
	stam = 100.0
	tired = false
	seat_card.armed = ""
	tt = RollcallCard.COST if seat_card.outstanding() else 0.0
	tt_tier = 0
	wrong = false
	inspection["current"] = {}
	inspection["queue"] = []


func _pressure_tick() -> void:
	_observe_pressure()
	var stage := int(pressure()["stage"])
	var messages: Array = _campus.get("pressure_messages", [])
	if stage <= pressure_seen or stage >= messages.size():
		return
	pressure_seen = stage
	if messages[stage] != null:
		_say(String(messages[stage]))



# ---- outing permit (school-day.js) ----

func _deadline() -> float:
	return 770.0 if tsec < 770.0 else (1070.0 if tsec < 1070.0 else SchoolClock.LIGHTS_OUT)


func permit() -> bool:
	if day < 2 or outing.is_empty() or int(outing.get("day", 0)) != day:
		return false
	var from := float(outing["from"])
	var until := float(outing["until"])
	var expect := 770.0 if from < 770.0 else (1070.0 if from < 1070.0 else SchoolClock.LIGHTS_OUT)
	return from >= 440.0 and from <= tsec and until == expect and tsec < until


func grant_outing(quiet: bool) -> bool:
	if day == 1:
		if not quiet:
			_say("第一天暂不开放外出登记 · 假条仍可使用")
		return false
	if SchoolClock.is_night(tsec):
		if not quiet:
			_say("熄灯后不能登记外出 · 请回宿舍")
		return false
	outing = {"day": day, "from": tsec, "until": _deadline()}
	_duty_grant("inspection" if quiet else "manual")
	if not quiet:
		_say("外出登记已记下 · %s；到场责任：%s" % [return_label(), duty_summary()])
	return true


func return_label() -> String:
	var until := float(outing["until"]) if permit() else _deadline()
	return "熄灯前回宿舍" if until == SchoolClock.LIGHTS_OUT else SchoolClock.fmt_clock(until) + " 回教室"


# ---- student council inspection (inspection.js) ----

func _warn_time(i: int) -> float:
	if _warn_times.is_empty():
		for t: float in INSPECT["times"]:
			_warn_times.append(SchoolClock.clock_time_before(t, INSPECT["warning_seconds"]))
	return float(_warn_times[i])


func _inspection_cross(d: int, before: float, after: float) -> void:
	if after <= before:
		return
	var times: Array = INSPECT["times"]
	for i in times.size():
		var key := "%d:%d" % [d, i]
		if after >= _warn_time(i) and after < times[i] and not inspection["warned"].has(key):
			inspection["warned"][key] = true
			var warning := "广播：「请各班同学注意，学生会将于%s到各班检查，请坐回自己的座位。」" % ("五点五十" if i else "十二点五十")
			if seat_card.armed == key: warning += " 名牌还竖着，我可以留在外面。"
			_say(warning)
		if before <= times[i] and after >= times[i] and not inspection["seen"].has(key):
			inspection["seen"][key] = true
			inspection["warned"][key] = true
			inspection["queue"].append({"day": d, "slot": i})


func inspection_active() -> bool:
	return not (inspection.get("current", {}) as Dictionary).is_empty()


func inspection_pending() -> bool:
	return inspection_active() or not (inspection.get("queue", []) as Array).is_empty()


func inspection_upcoming() -> bool:
	if inspection_active():
		return false
	var times: Array = INSPECT["times"]
	for i in times.size():
		var key := "%d:%d" % [day, i]
		if not inspection["seen"].has(key) and tsec >= _warn_time(i) and tsec < times[i]:
			return true
	return false


func _late_bonus() -> float:
	return float(INSPECT["late_limit"]) * (_perk_factor(0.15) - 1.0)


func _stale(item: Dictionary, at_seat: bool = false) -> bool:
	var limit := float(INSPECT["late_limit"]) + (_late_bonus() if at_seat else 0.0)
	return int(item["day"]) != day or tsec > float(INSPECT["times"][int(item["slot"])]) + limit


func inspection_points() -> Array:
	var cur: Dictionary = inspection.get("current", {})
	return cur.get("points", [])


## inspection.js points: up to six standing spots 30–66 units around the player, 15 apart.
static func ring_points(me: Vector2, can_stand: Callable) -> Array:
	var result: Array = []
	for i in 20:
		if result.size() >= 6:
			break
		var a := i * TAU / 20.0
		for j in 4:
			var p := me + Vector2(cos(a), sin(a)) * (30.0 + j * 12.0)
			if not can_stand.call(p):
				continue
			var spaced := true
			for q: Vector2 in result:
				if q.distance_to(p) <= 15.0:
					spaced = false
			if spaced:
				result.append(p)
			break
	return result


func _inspection_tick(dt: float, ctx: Dictionary) -> void:
	inspection["calm"] = maxf(0.0, float(inspection.get("calm", 0.0)) - dt)
	var c: Dictionary = inspection["current"]
	var world_id := String(ctx.get("world_id", ""))
	var w: Vector2 = ctx.get("w", Vector2.ZERO)
	var can_stand: Callable = ctx.get("can_stand", func(_p: Vector2) -> bool: return true)
	if c.is_empty():
		var queue: Array = inspection["queue"]
		while not queue.is_empty() and _stale(queue[0], at_my_seat(world_id, w)):
			_duty_cancel(queue.pop_front())
		if not queue.is_empty():
			var item: Dictionary = queue.pop_front()
			start_inspection(item, world_id, w, can_stand)
		return
	if c.get("proxy", false):
		c["t"] = float(c["t"]) + dt
		if float(c["t"]) >= INSPECT["duration"]: _inspection_finish(c, world_id, w)
		return
	if c["room"] != world_id:
		c["room"] = world_id
		c["points"] = _points_json(ring_points(w, can_stand))
	if not at_my_seat(world_id, w):
		c["compliant"] = false
	elif not c["compliant"] and int(c["day"]) == day:
		# A student who gets back just after the bell can still answer in person.
		var late_by := tsec - float(INSPECT["times"][int(c["slot"])])
		var bonus := _late_bonus()
		if bonus > 0.0 and late_by >= 0.0 and late_by <= bonus: c["compliant"] = true
	c["t"] = float(c["t"]) + dt
	if bool(ctx.get("moving", false)):
		c["move"] = float(c["move"]) + dt
		while float(c["move"]) >= INSPECT["move_every"]:
			c["move"] = float(c["move"]) - INSPECT["move_every"]
			_add_violation(INSPECT["move_violation"], false)
	if _looking(c, w, float(ctx.get("ang", 0.0)), float(ctx.get("pitch", 0.0)), ctx.get("line_clear", Callable())):
		c["look"] = float(c["look"]) + dt
		while float(c["look"]) >= 1.0:
			c["look"] = float(c["look"]) - 1.0
			change_san(-float(INSPECT["gaze_san"]), 0.0)
	if float(c["t"]) >= INSPECT["duration"]:
		_inspection_finish(c, world_id, w)


static func _points_json(points: Array) -> Array:
	var out: Array = []
	for p: Vector2 in points:
		out.append([p.x, p.y])
	return out


## Looking at a silhouette: within 95 units, within 0.42 rad of the heading, line not blocked.
func _looking(c: Dictionary, me: Vector2, ang: float, pitch: float, line_clear: Callable) -> bool:
	if absf(pitch) > 0.9:
		return false
	for xy: Array in c["points"]:
		var p := Vector2(xy[0], xy[1])
		var d := me.distance_to(p)
		if d > 1.0 and d < 95.0 and CampusGeometry.ang_diff(ang, atan2(p.y - me.y, p.x - me.x)) < 0.42:
			if not line_clear.is_valid() or line_clear.call(me, p):
				return true
	return false


func _inspection_finish(c: Dictionary, world_id: String, w: Vector2) -> void:
	inspection["current"] = {}
	var key := "%d:%d" % [int(c["day"]), int(c["slot"])]
	if inspection["settled"].has(key):
		return
	var good := bool(c["compliant"])
	var proxy := bool(c.get("proxy", false))
	inspection["settled"][key] = "proxy" if proxy else ("present" if good else "absent")
	if good: seat_card.attended(key)
	inspection["calm"] = 8.0
	inspection["calm_room"] = String(c["room"])
	_events.append({"kind": "inspection", "day": int(c["day"]), "slot": int(c["slot"]), "compliant": good, "result": inspection["settled"][key]})
	_duty_settle(c, false, good)
	if proxy:
		_say("我捏着手里的底联。刚才那声「到」，确实不是我答的。" if seat_card.checked else "点名册上已经打了勾。我没有开过口。去保安岗核对底联。")
		return
	change_san(-float(INSPECT["good_san"] if good else INSPECT["bad_san"]), 0.0)
	_add_violation(-INSPECT["good_violation"] if good else INSPECT["bad_violation"], false)
	change_assimilation(INSPECT["assimilation"] if good else -INSPECT["assimilation"])
	if good and key == "1:0":
		_events.append({"kind": "rollcall_sound", "cue": "dread.chair"})
		_say("我答了「到」。老师又念了一遍我的名字。旁边的空椅子响了一下。")
	else:
		_say("我：黑影散开了。我一直坐在自己的座位上。" if good else "我：黑影散开了。它们记下了那个空着的座位。")
	_settle_san()
	if tt >= 100.0:
		_resolve_assimilation()
	if good and at_my_seat(world_id, w):
		grant_outing(true)



# ---- attendance duties (modules/patrol-world/attendance.js) ----

func _check_clock(d: int, slot: int) -> float:
	return (d - 1) * 1440.0 + float(INSPECT["times"][slot])


func duty_summary() -> String:
	var ids: Array = []
	for duty: Dictionary in duties["list"]:
		if duty["status"] == "pending" and not ids.has(duty["targetCheckId"]):
			ids.append(duty["targetCheckId"])
	ids.sort_custom(func(a: String, b: String) -> bool:
		var x := a.split(":")
		var y := b.split(":")
		return int(x[0]) < int(y[0]) or (int(x[0]) == int(y[0]) and int(x[1]) < int(y[1])))
	var parts: PackedStringArray = []
	for id: String in ids:
		var p := id.split(":")
		parts.append("第 %s 天 %s" % [p[0], SchoolClock.fmt_clock(float(INSPECT["times"][int(p[1])]))])
	return "、".join(parts)


## The next check that has not been seen (after `after` when given).
func _next_check(after: Variant = null) -> Dictionary:
	var now := game_clock()
	var d: int = int(after["day"]) if after != null else maxi(1, int(floor(now / 1440.0)) + 1)
	var slot := 0
	if after != null:
		slot = int(after["slot"]) + 1
		if slot > 1:
			d += 1
			slot = 0
	var guard := 0
	while ((after == null and _check_clock(d, slot) <= now) or inspection["seen"].has("%d:%d" % [d, slot])) and guard < 1000:
		guard += 1
		slot += 1
		if slot > 1:
			d += 1
			slot = 0
	return {"day": d, "slot": slot, "id": "%d:%d" % [d, slot]}


func _duty_prune() -> void:
	var pending: Array = []
	var done: Array = []
	for duty: Dictionary in duties["list"]:
		(pending if duty["status"] == "pending" else done).append(duty)
	duties["list"] = pending + done.slice(maxi(0, done.size() - 20))


func _duty_grant(source: String) -> void:
	var target := _next_check()
	if seat_card.armed == target["id"]:
		seat_card.armed = ""
		_say("登记的是本人到场。我把桌上的名牌放平了。")
	for duty: Dictionary in duties["list"]:
		if duty["status"] == "pending" and duty["targetCheckId"] == target["id"]:
			return
	duties["seq"] = int(duties["seq"]) + 1
	duties["list"].append({"dutyId": "duty-%d" % duties["seq"], "source": source, "issuedAt": active_seconds, "targetCheckId": target["id"], "status": "pending"})
	_duty_prune()


func _duty_settle(c: Dictionary, excused: bool, compliant: bool) -> void:
	var key := "%d:%d" % [int(c["day"]), int(c["slot"])]
	var matching: Array = []
	for duty: Dictionary in duties["list"]:
		if duty["status"] == "pending" and duty["targetCheckId"] == key:
			matching.append(duty)
	if matching.is_empty() or duties["processed"].has(key):
		return
	var status := "excused" if excused else ("fulfilled" if compliant else "absent")
	duties["processed"][key] = status
	for duty: Dictionary in matching:
		duty["status"] = status
		duty["settledAt"] = active_seconds
	if not compliant and not excused:
		_events.append({"kind": "absence", "id": key})
	_duty_prune()


func _duty_cancel(c: Dictionary) -> void:
	var old := "%d:%d" % [int(c["day"]), int(c["slot"])]
	if seat_card.armed == old: seat_card.armed = ""
	var next := _next_check(c)
	if _check_clock(next["day"], next["slot"]) <= game_clock():
		next = _next_check()
	for duty: Dictionary in duties["list"]:
		if duty["status"] == "pending" and duty["targetCheckId"] == old:
			duty["targetCheckId"] = next["id"]


## Events for other modules (an absence after a registered outing makes the patrol permanent).
func take_events() -> Array:
	var out := _events
	_events = []
	return out


## Shared with developer staging; normal starts still go through the timed queue.
func start_inspection(item: Dictionary, world_id: String, w: Vector2, can_stand: Callable) -> void:
	var id := "%d:%d" % [int(item["day"]), int(item["slot"])]
	if inspection_active() or inspection["settled"].has(id): return
	var present := at_my_seat(world_id, w)
	var proxy := seat_card.armed == id and not present and not _promised_check(id)
	if seat_card.armed == id: seat_card.armed = ""
	inspection["current"] = {"day": item["day"], "slot": item["slot"], "t": 0.0, "look": 0.0, "move": 0.0,
		"compliant": present, "proxy": proxy, "room": world_id, "points": [] if proxy else _points_json(ring_points(w,can_stand))}
	if proxy:
		var room: Variant = _room(world_id)
		seat_card.borrowed_at(id, String(room["name"]) if room != null else ("校园室外" if world_id == "out" else ""))
		tt = minf(100.0, tt + RollcallCard.COST)
		_events.append({"kind": "rollcall_sound", "cue": "dread.call"})
		_events.append({"kind": "empty_seat_answer", "stamp": id})
		_say("喇叭里有人替我答了声「到」。是我自己的声音。")
		if tt >= 100.0: _resolve_assimilation()
		return
	_say("我：走廊里的声音一下子停了。一圈黑影站在附近——别动，也别看它们。")


func _promised_check(id: String) -> bool:
	for duty: Dictionary in duties["list"]:
		if duty["status"] == "pending" and duty["targetCheckId"] == id: return true
	return false


func looking_at_card(pitch: float) -> bool:
	return at_card_seat() and pitch <= RollcallCard.LOOK_DOWN


func at_card_seat() -> bool:
	return seated and seat_id == name_card_seat() and not inspection_pending()


func name_card_seat() -> String:
	return _campus.get("own_seat", {}).get("seatId", "")


func read_seat_card(world_id: String, at: Vector2) -> Dictionary:
	if not at_my_seat(world_id, at) or inspection_pending(): return {}
	var next := _next_check()
	var offer := seat_card.offer(next, day, _promised_check(next["id"]))
	if not seat_card.heard_promise:
		offer["text"] += "\n" + RollcallCard.PROMISE
		seat_card.heard_promise = true
	if offer.get("leave", false) and tt + RollcallCard.COST >= 100:
		offer["text"] += "\n按我现在的同化，空座一开口就会到达上限。"
	return offer


## Recheck the actor's seat, the bell and the target when the choice arrives.
func sign_seat_card(world_id: String, at: Vector2, target: String, leave: bool) -> String:
	var offer := read_seat_card(world_id, at)
	if not offer.has("target") or offer["target"] != target or offer["leave"] != leave:
		return "时机已经过去。翻开笔记可以核对当前点名记录。"
	seat_card.armed = target if leave else ""
	return "我把名牌留给了空座。去保安岗找那张签收单。" if leave else "名牌放平了，这次我自己应到。"


## systems.js rewindGameTime: pressure high-water mark cannot be erased by rewinding.
func rewind_game_time(minutes: float) -> void:
	if not is_finite(minutes) or minutes<=0: return
	_observe_pressure()
	var remaining:=minutes
	while remaining>0:
		var start:=SchoolClock.DAY_END if tsec<=SchoolClock.DAY_START else tsec
		var used:=minf(remaining,start-SchoolClock.DAY_START)
		tsec=start-used
		if start>=SchoolClock.LIGHTS_OUT+10 and tsec<SchoolClock.LIGHTS_OUT+10 and day>1: day-=1
		remaining-=used
