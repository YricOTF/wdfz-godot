class_name AtmosDirector
extends RefCounted
## Personal atmospheric cues. Only the director spends the shared scare budget.
## Positions in emitted events use the source room's rule coordinates so a network
## client can place them after applying its own scene frame.
const STRONG := ["F1"]
const COOLDOWN := {"F1": 155.0, "F2": 62.0, "F6": 85.0}
const WORLD := 0
const PHONE := 1
const MAP := 2
const BLOCKED := 3
const LAUGH_NOTE := "笑声像从走廊拐角传来。我绕过去，只看见墙上的旧喇叭。听到笑声不一定有危险。"

var rng := RandomNumberGenerator.new()
var age := 0.0
var grace := 30.0
var next_roll := 12.0
var last: Dictionary = {}
var flash_areas: Dictionary = {}


func _init() -> void:
	rng.randomize()


func capture() -> Dictionary:
	return {"time": age, "random": RandomState.capture(rng), "next": maxf(0.0, next_roll), "last": last.duplicate(),
		"areas": flash_areas.duplicate()}


static func valid(data: Variant) -> bool:
	if not data is Dictionary: return false
	if data.is_empty(): return true
	if not RandomState.valid(data.get("random")) or not SaveSchema.number_in(data.get("time"), 0, SaveSchema.MAX_SECONDS): return false
	if not SaveSchema.number_in(data.get("next"), 0, 120): return false
	for key: String in ["last", "areas"]:
		if not data.get(key) is Dictionary: return false
		for name: Variant in data[key]:
			if not name is String or (key == "last" and not COOLDOWN.has(name)): return false
			if not SaveSchema.number_in(data[key][name], 0, float(data.time)): return false
	return true


func restore(data: Dictionary) -> void:
	if data.is_empty(): return
	RandomState.restore(rng, data)
	age = data.time
	next_roll = data.next
	last = data.last.duplicate()
	flash_areas = data.areas.duplicate()
	grace = 30.0


static func frequency(san: float, hard: bool, pace: float) -> float:
	return (1.0 + 0.85 * (1.0 - clampf(san / 100.0, 0.0, 1.0))) * (1.5 if hard else 1.0) * pace


func tick(dt: float, budget: DreadModule, ctx: Dictionary) -> Dictionary:
	if dt <= 0.0: return {}
	age += dt
	grace = maxf(0.0, grace - dt)
	var surface := int(ctx.get("surface", WORLD))
	if ctx.get("blocked", false) or surface != WORLD or grace > 0.0 or budget.t < 30.0: return {}
	var rate := frequency(float(ctx.get("san", 100.0)), ctx.get("diff", "easy") == "hard", budget.pace())
	next_roll -= dt * rate
	if next_roll > 0.0: return {}
	next_roll = rng.randf_range(22.0, 46.0)
	var candidates: Array = ["F1", "F2", "F6"]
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
	var rooms := CampusData.rooms()
	var local := CampusGeometry.to_scene(rooms.get(p.scene), target)
	var at := campus_space.frame(scene).affine_inverse() * (campus_space.frame(p.scene) * Vector3(local.x, p.fy, local.y))
	return CampusGeometry.to_world(rooms.get(scene), at.x, at.z)


func offer(kind: String, budget: DreadModule, ctx: Dictionary) -> Dictionary:
	if not COOLDOWN.has(kind) or grace > 0.0 or budget.t < 30.0 or ctx.get("blocked", false): return {}
	var strength := 2 if kind in STRONG else 1
	if strength == 2 and ctx.get("safe", false): return {}
	if not budget.allow(strength) or age - float(last.get(kind, -1000.0)) < float(COOLDOWN[kind]): return {}
	var surface := int(ctx.get("surface", WORLD))
	if surface != WORLD: return {}
	var where := budget.area()
	var scene := String(ctx.get("scene", ""))
	var event := {"id": kind, "area": where, "scene": scene, "side": -1 if rng.randi_range(0, 1) == 0 else 1}
	match kind:
		"F1":
			if age - float(flash_areas.get(where, -1000.0)) < 600.0: return {}
			flash_areas[where] = age
			# Old outdoor areas expire; a long run need only remember the last ten minutes.
			for area: String in flash_areas.keys():
				if age - float(flash_areas[area]) >= 600.0: flash_areas.erase(area)
		"F2":
			var me := Vector2(ctx.x, ctx.y)
			var threat: Variant = ctx.get("watcher_at")
			if threat is Callable: threat = threat.call()
			var decoy := rng.randf() < .30
			var angle := rng.randf() * TAU
			if threat is Vector2 and me.distance_squared_to(threat) > 1.0:
				angle = me.direction_to(threat).angle()
				if decoy: angle += rng.randf_range(PI * .60, TAU - PI * .60)
			var point := me + Vector2.from_angle(angle) * rng.randf_range(6.0, 15.0) / CampusGeometry.U2M
			event.merge({"x": point.x, "y": point.y, "muffled": budget.place(point).muffled, "decoy": decoy})
	event["seconds"] = rng.randf_range(2.0, 4.0) if kind == "F6" else (.86 if kind == "F1" else 1.6)
	last[kind] = age
	budget.note(kind, strength)
	return event
