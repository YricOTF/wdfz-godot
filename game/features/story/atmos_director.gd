class_name AtmosDirector
extends RefCounted
## Personal atmospheric cues. Only the director spends the shared scare budget.
## Positions in emitted events use the source room's rule coordinates so a network
## client can place them after applying its own scene frame.
const STRONG := ["F1", "F3", "F7"]
const COOLDOWN := {"F1": 155.0, "F2": 62.0, "F3": 150.0, "F4": 90.0,
	"F5": 75.0, "F6": 85.0, "F7": 130.0, "F8": 70.0, "F9": 0.0}
const GLITCH_AREA_COOLDOWN := 180.0
const WORLD := 0
const PHONE := 1
const MAP := 2
const BLOCKED := 3
const LAUGH_NOTE := "笑声像从走廊拐角传来。尾音有点像旧喇叭的回响。听到笑声不一定有危险。"

var rng := RandomNumberGenerator.new()
var age := 0.0
var grace := 30.0
var next_roll := 12.0
var last: Dictionary = {}
var flash_areas: Dictionary = {}
var glitch_areas: Dictionary = {}
var clock_day := 0
var clock_count := 0
var map_count := 0
var _surface := BLOCKED


func _init() -> void:
	rng.randomize()


func capture() -> Dictionary:
	return {"time": age, "random": RandomState.capture(rng), "next": maxf(0.0, next_roll), "last": last.duplicate(),
		"areas": flash_areas.duplicate(), "glitches": glitch_areas.duplicate(), "day": clock_day, "clocks": clock_count, "maps": map_count}


static func valid(data: Variant) -> bool:
	if not data is Dictionary: return false
	if data.is_empty(): return true
	if not RandomState.valid(data.get("random")) or not SaveSchema.number_in(data.get("time"), 0, SaveSchema.MAX_SECONDS): return false
	if not SaveSchema.number_in(data.get("next"), 0, 120) or not SaveSchema.is_integer(data.get("day"), 0, 1000000): return false
	if not SaveSchema.is_integer(data.get("clocks"), 0, 2) or not SaveSchema.is_integer(data.get("maps"), 0, 3): return false
	for key: String in ["last", "areas", "glitches"]:
		var entries: Variant = data.get(key, {} if key == "glitches" else null)
		if not entries is Dictionary: return false
		for name: Variant in entries:
			if not name is String or (key == "last" and not COOLDOWN.has(name)): return false
			if not SaveSchema.number_in(entries[name], 0, float(data.time)): return false
	return true


func restore(data: Dictionary) -> void:
	if data.is_empty(): return
	RandomState.restore(rng, data)
	age = data.time
	next_roll = data.next
	last = data.last.duplicate()
	flash_areas = data.areas.duplicate()
	glitch_areas = data.get("glitches", {}).duplicate()
	clock_day = int(data.day)
	clock_count = int(data.clocks)
	map_count = int(data.maps)
	grace = 30.0
	_surface = BLOCKED


static func clock_safe(minutes: float) -> bool:
	return minutes < SchoolClock.SLOW_T0 - 5.0 or minutes > SchoolClock.SLOW_T1 + 5.0


static func frequency(san: float, hard: bool, pace: float) -> float:
	return (1.0 + 0.85 * (1.0 - clampf(san / 100.0, 0.0, 1.0))) * (1.5 if hard else 1.0) * pace


func tick(dt: float, budget: DreadModule, ctx: Dictionary) -> Dictionary:
	if dt <= 0.0: return {}
	age += dt
	grace = maxf(0.0, grace - dt)
	var surface := int(ctx.get("surface", WORLD))
	var opened := surface != _surface
	_surface = surface
	if ctx.get("blocked", false) or surface == BLOCKED or grace > 0.0 or budget.t < 30.0: return {}
	var rate := frequency(float(ctx.get("san", 100.0)), ctx.get("diff", "easy") == "hard", budget.pace())
	if surface == MAP:
		if opened and rng.randf() < minf(.65, .24 * rate):
			return offer("F5", budget, ctx)
		return {}
	next_roll -= dt * rate
	if surface == PHONE and opened and rng.randf() < minf(.6, .20 * rate):
		var clock := offer("F4", budget, ctx)
		if not clock.is_empty(): return clock
	if next_roll > 0.0: return {}
	next_roll = rng.randf_range(22.0, 46.0)
	if surface == PHONE: return offer("F4", budget, ctx)
	var candidates: Array = ["F1", "F2", "F3", "F6", "F7", "F8", "F9"]
	while not candidates.is_empty():
		var index := rng.randi_range(0, candidates.size() - 1)
		var kind: String = candidates.pop_at(index)
		var event := offer(kind, budget, ctx)
		if not event.is_empty(): return event
	next_roll = rng.randf_range(5.0, 11.0)
	return {}


## Resolve the patroller across campus frames only when a laugh is actually sampled.
## A main-floor door and the adjacent courtyard share a world even when their local
## coordinates are different. Private worlds have no direction from here.
static func watcher_position(watcher: PatrolModule, scene: String, campus_space: CampusSpace) -> Variant:
	if watcher == null: return null
	var p := watcher.position()
	var target := Vector2(p.x, p.y)
	if p.scene == scene: return target
	if campus_space == null or not campus_space.contains(p.scene) or not campus_space.contains(scene): return null
	var rooms := campus_space.rooms
	var local := CampusGeometry.to_scene(rooms.get(p.scene), target)
	var at := campus_space.frame(scene).affine_inverse() * (campus_space.frame(p.scene) * Vector3(local.x, p.fy, local.y))
	return CampusGeometry.to_world(rooms.get(scene), at.x, at.z)


func _take_area_time(areas: Dictionary, where: String, period: float) -> bool:
	if age - float(areas.get(where, -1000.0)) < period: return false
	for area: String in areas.keys():
		if age - float(areas[area]) >= period: areas.erase(area)
	areas[where] = age
	return true


func offer(kind: String, budget: DreadModule, ctx: Dictionary) -> Dictionary:
	if not COOLDOWN.has(kind) or grace > 0.0 or budget.t < 30.0 or ctx.get("blocked", false): return {}
	var strength := 2 if kind in STRONG else 1
	if strength == 2 and ctx.get("safe", false): return {}
	if not budget.allow(strength) or age - float(last.get(kind, -1000.0)) < float(COOLDOWN[kind]): return {}
	var surface := int(ctx.get("surface", WORLD))
	if surface != (PHONE if kind == "F4" else MAP if kind == "F5" else WORLD): return {}
	var where := budget.area()
	var scene := String(ctx.get("scene", ""))
	var event := {"id": kind, "area": where, "scene": scene, "side": -1 if rng.randi_range(0, 1) == 0 else 1}
	match kind:
		"F1":
			if not _take_area_time(flash_areas, where, 600.0): return {}
		"F2":
			var me := Vector2(ctx.x, ctx.y)
			var threat: Variant = ctx.get("watcher_at")
			if threat is Callable: threat = threat.call()
			var decoy := rng.randf() < .30
			var angle := rng.randf() * TAU
			if threat is Vector2 and me.distance_squared_to(threat) > 1.0:
				angle = me.direction_to(threat).angle()
				if decoy: angle += rng.randf_range(PI * .60, TAU - PI * .60)
			elif not decoy:
				return {}
			var point := me + Vector2.from_angle(angle) * rng.randf_range(6.0, 15.0) / CampusGeometry.U2M
			event.merge({"x": point.x, "y": point.y, "muffled": budget.place(point).muffled, "decoy": decoy})
		"F4":
			var day := int(ctx.get("day", 1))
			if clock_day != day:
				clock_day = day
				clock_count = 0
			if clock_count >= 2 or not clock_safe(float(ctx.tsec)): return {}
			clock_count += 1
			event["mode"] = rng.randi_range(0, 2)
			event["shift"] = rng.randi_range(7, 26) * int(event.side)
		"F5":
			if map_count >= 3: return {}
			map_count += 1
			event["angle"] = rng.randf() * TAU
		"F8":
			if float(ctx.get("san", 100.0)) >= 32.0: return {}
			var end := _corridor_end(ctx, budget)
			if not end.is_finite(): return {}
			event.merge({"x": end.x, "y": end.y})
		"F9":
			if not _take_area_time(glitch_areas, where, GLITCH_AREA_COOLDOWN): return {}
			event["seconds"] = rng.randf_range(.30, 1.20)
	if not event.has("seconds"):
		event["seconds"] = rng.randf_range(2.0, 4.0) if kind in ["F4", "F5", "F6", "F8"] else (.86 if kind in ["F1","F3"] else (rng.randf_range(.20, .30) if kind == "F7" else 1.6))
	last[kind] = age
	budget.note(kind, strength)
	return event


## The long, empty tile strip runs alongside classroom/lab/office doors. The
## familiar student stands on its last visible tile, never in an adjacent room.
func _corridor_end(ctx: Dictionary, budget: DreadModule) -> Vector2:
	var room: Dictionary = budget._rooms.get(String(ctx.scene), {})
	if room.get("host", "") not in ["teach", "lab", "admin"]: return Vector2.INF
	var me := Vector2(ctx.x, ctx.y)
	var row := floori((me.y - float(room.oy)) / float(room.th))
	var first_hall_row := 17 if room.host == "admin" else 16
	if row < first_hall_row or row >= int(room.rows) - 1: return Vector2.INF
	var along := Vector2.from_angle(float(ctx.ang))
	var end := Vector2.INF
	for metres in range(2, 23, 2):
		var p := me + along * float(metres) / CampusGeometry.U2M
		if CampusGeometry.tile_at(room, p) != "." or not budget._line_clear(me, p): break
		if metres >= 8: end = p
	return end
