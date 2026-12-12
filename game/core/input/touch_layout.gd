class_name TouchLayout
extends RefCounted
## Every touch control placed on its own: centres as percentages of the view, a size per control (70–150 %) and one
## opacity for all. Sizes, safe edges and collisions are resolved for each viewport with the reference mobile.js
## clearance (8 px edges, nearest free position). Version 1 stored three groups (stick, actions, tools); they are
## migrated to the single controls they held.

const IDS := ["stick", "pause", "map", "manual", "hot1", "hot2", "torch", "interact", "sprint", "bag", "lesson"]
const PLACEMENT_ORDER := ["stick", "interact", "sprint", "hot1", "hot2", "torch", "pause", "map", "manual", "bag", "lesson"]
const LABELS := {"bag": "背包", "lesson": "课堂互动", "stick": "移动摇杆", "sprint": "疾跑", "interact": "交互", "manual": "手册", "torch": "手电",
	"hot1": "快捷栏 1", "hot2": "快捷栏 2", "tasks": "任务与计划", "map": "地图", "pause": "暂停"}
const BASE := {"bag": Vector2(52,52), "lesson": Vector2(52,52), "stick": Vector2(168,168), "sprint": Vector2(64,64), "interact": Vector2(88,88),
	"manual": Vector2(52,52), "torch": Vector2(62,62), "hot1": Vector2(64,64), "hot2": Vector2(64,64),
	"map": Vector2(52,52), "pause": Vector2(52,52)}
## Smallest size on any screen: 44 px touch targets, a stick that can still be steered.
const MIN := {"bag": Vector2(44,44), "lesson": Vector2(44,44), "stick": Vector2(100, 100), "sprint": Vector2(48,48), "interact": Vector2(56,56),
	"manual": Vector2(44,44), "torch": Vector2(44,44), "hot1": Vector2(44,44), "hot2": Vector2(44,44),
	"map": Vector2(44,44), "pause": Vector2(44,44)}
const DEFAULTS := {"bag": Vector2(71, 7), "lesson": Vector2(63, 7), "stick": Vector2(19, 78),
	"pause": Vector2(95, 7), "map": Vector2(87, 7), "manual": Vector2(79, 7),
	"hot1": Vector2(89, 43), "hot2": Vector2(89, 43), "torch": Vector2(94, 59),
	"interact": Vector2(87, 76), "sprint": Vector2(94, 90)}
const SIZE_LIMITS := [70, 150]
const OPACITY_LIMITS := [35, 100]
## Version-1 group members: offsets of each control's centre from the group centre, in percent of 1280 × 720.
const V1 := {"actions": {"sprint": Vector2(0, -4.9), "interact": Vector2(0, 4.9)},
	"tools": {"manual": Vector2(-8.2, 0), "torch": Vector2(-2.7, 0), "hot1": Vector2(2.7, 0), "hot2": Vector2(8.2, 0)}}


static func _num(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(float(v))


## Keep only finite centres inside 0–100 %, sizes inside the limits and the opacity; migrate version-1 groups.
static func normalize(raw: Variant) -> Dictionary:
	var out := {}
	if not raw is Dictionary:
		return out
	var src: Dictionary = (raw as Dictionary).duplicate(true)
	for group: String in V1:
		var g: Variant = src.get(group)
		if g is Dictionary and _num(g.get("x")) and _num(g.get("y")):
			for id: String in V1[group]:
				if not src.has(id):
					var off: Vector2 = V1[group][id]
					src[id] = {"x": float(g.x) + off.x, "y": float(g.y) + off.y}
	for id: String in IDS:
		var p: Variant = src.get(id)
		if not p is Dictionary or not _num(p.get("x")) or not _num(p.get("y")):
			continue
		var e := {"x": clampf(float(p.x), 0, 100), "y": clampf(float(p.y), 0, 100)}
		if _num(p.get("s")):
			e["s"] = clampi(roundi(float(p.s)), SIZE_LIMITS[0], SIZE_LIMITS[1])
		out[id] = e
	if _num(src.get("opacity")):
		out["opacity"] = clampi(roundi(float(src.opacity)), OPACITY_LIMITS[0], OPACITY_LIMITS[1])
	return out


static func size_of(raw: Dictionary, id: String) -> int:
	var e: Variant = raw.get(id)
	return int(e.get("s", 100)) if e is Dictionary else 100


static func opacity(raw: Dictionary) -> float:
	return float(raw.get("opacity", 100)) / 100.0


static func status_reserve(view: Vector2, origin: Vector2 = Vector2.ZERO) -> Rect2:
	return Rect2(origin, Vector2(minf(320, view.x * 0.50), 53))


## Map the OS safe rectangle into the canvas, including any letterbox offset.
static func safe_area(view: Vector2, display_safe: Rect2, canvas_to_screen: Transform2D) -> Rect2:
	var visible := Rect2(Vector2.ZERO, view)
	var safe := (canvas_to_screen.affine_inverse() * display_safe).intersection(visible)
	return safe if safe.has_area() else visible


static func resolve(view: Vector2, raw: Dictionary, percent: int, reserved: Array[Rect2] = [], safe: Rect2 = Rect2()) -> Dictionary:
	var layout := normalize(raw)
	var area := safe if safe.has_area() else Rect2(Vector2.ZERO, view)
	var bounds := Rect2(area.position + Vector2(8, 8), (area.size - Vector2(16, 16)).max(Vector2(44, 44)))
	# A landscape inset or a migrated group can leave no space at the
	# requested size. Reflow without changing the saved centres or sizes.
	for factor: float in [1.0, .9, .8, .65, .5, 0.0]:
		var placed := _place(view, layout, percent, reserved, bounds, factor)
		if not placed.is_empty(): return placed
	return {}


static func _place(view: Vector2, layout: Dictionary, percent: int, reserved: Array[Rect2], bounds: Rect2, factor: float) -> Dictionary:
	var used: Array[Rect2] = reserved.duplicate()
	var out := {}
	# Keep default rows together. Custom positions can bunch up, so place larger targets first there.
	var customized := IDS.any(func(id: String) -> bool: return layout.has(id))
	for id: String in PLACEMENT_ORDER if customized else IDS:
		var extent: Vector2 = BASE[id] * clampf(percent / 100.0, .85, 1.25) * (float(size_of(layout, id)) / 100.0)
		# Very short viewports still reserve a useful view area. Buttons keep 44 px targets.
		extent *= factor * minf(1.0, maxf(.5, (view.y - 92) / (340.0 if view.x < 540.0 else 300.0)))
		extent = extent.max(MIN[id]).min(bounds.size)
		var at: Vector2 = DEFAULTS[id] * view / 100
		if id in ["hot1", "hot2"]:
			var half_gap := (extent.x + 10.0) * 0.5
			var midpoint := minf(at.x, bounds.end.x - extent.x * 0.5 - half_gap)
			at.x = midpoint + (half_gap if id == "hot2" else -half_gap)
		if id == "interact" and view.y < 440.0 and not layout.has("sprint"):
			# Short landscapes use more horizontal separation between the two lower actions.
			at.x = minf(at.x, view.x * 0.94 - extent.x)
		if layout.has(id):
			at = Vector2(float(layout[id].x), float(layout[id].y)) * view / 100
		var allowed := bounds
		if id == "stick":
			allowed.size.x = maxf(extent.x, bounds.size.x * 0.36)
		var desired := _clamp(Rect2(at - extent * .5, extent), allowed)
		var rect := _nearest_clear(desired, allowed, used)
		if factor > 0.0 and not _clear(rect, used): return {}
		out[id] = rect
		used.append(rect)
	return out


## Draw from the point where each finger lands. A saved stick position shifts the left start area.
static func stick_area(view: Vector2, anchor: Rect2) -> Rect2:
	var anchor_center := anchor.get_center()
	var right := clampf(anchor_center.x + anchor.size.x * 0.72, view.x * 0.24, view.x * 0.36)
	var top := clampf(anchor_center.y - view.y * 0.60, minf(72.0, view.y * 0.25), view.y * 0.55)
	return Rect2(Vector2(8, top), Vector2(right - 8, maxf(0.0, view.y - top - 8)))


static func _clamp(rect: Rect2, bounds: Rect2) -> Rect2:
	return Rect2(rect.position.clamp(bounds.position, bounds.end - rect.size), rect.size)


static func _clear(rect: Rect2, used: Array[Rect2]) -> bool:
	for other: Rect2 in used:
		if rect.grow(4).intersects(other.grow(4)):
			return false
	return true


static func _nearest_clear(want: Rect2, bounds: Rect2, used: Array[Rect2]) -> Rect2:
	if _clear(want, used):
		return want
	var best := want
	var distance := INF
	# The closest free position on each axis is either the requested
	# coordinate, a safe edge or flush against an obstacle's clearance.
	# A grid can miss a narrow slot and return the original overlapping rect.
	var limit := bounds.end - want.size
	var xs := PackedFloat32Array([want.position.x, bounds.position.x, limit.x])
	var ys := PackedFloat32Array([want.position.y, bounds.position.y, limit.y])
	for other in used:
		xs.append(other.position.x - want.size.x - 8.001)
		xs.append(other.end.x + 8.001)
		ys.append(other.position.y - want.size.y - 8.001)
		ys.append(other.end.y + 8.001)
	for y in ys:
		if y < bounds.position.y or y > limit.y: continue
		for x in xs:
			if x < bounds.position.x or x > limit.x: continue
			var candidate := Rect2(Vector2(x, y), want.size)
			var d := candidate.position.distance_squared_to(want.position)
			if d < distance and _clear(candidate, used):
				distance = d
				best = candidate
	return best


## The resolved places written back as centres, keeping each control's size and the opacity.
static func centres(rects: Dictionary, view: Vector2, keep: Dictionary = {}) -> Dictionary:
	var out := {}
	for id: String in IDS:
		var p: Vector2 = (rects[id] as Rect2).get_center() / view * 100.0
		out[id] = {"x": p.x, "y": p.y}
		var e: Variant = keep.get(id)
		if e is Dictionary and e.has("s"):
			out[id]["s"] = e.s
	if keep.has("opacity"):
		out["opacity"] = keep.opacity
	return out


## Snap a centre (percent) to the editor grid.
static func snap(p: Vector2, step: float = 2.5) -> Vector2:
	return Vector2(roundf(p.x / step) * step, roundf(p.y / step) * step)
