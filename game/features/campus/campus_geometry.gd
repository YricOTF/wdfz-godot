class_name CampusGeometry
extends RefCounted
## Pure ports of the Web version's spatial rules (reference wd-fz.github.io@0bf508a):
## world.js worldToScene, core.js angDiff, interact.js nearWorld/tileLOS/tileVisible,
## world.js doorWorld, modules/campus-link/doors.js port/local/cross.
## Layout dictionaries are the JSON exported by tools/export_scenes from the old game itself.
##
## Old coordinates: world units (1 unit = 1/9 m), x east, y south, heading `ang` with
## forward = (cos ang, sin ang). Godot: metres, forward = -Z rotated by yaw.

const U2M := 1.0 / 9.0
const TTILE := 9.0
const PRAD := 3.0
const STANDING_EYE := 1.65  # metres above the feet
const SEATED_EYE := 1.12
const CLASSROOM_DESK_TOP := .761
const CLASSROOM_DESK_SETBACK := .14
const NEAR_ROOM := 24.0
const NEAR_BUILDING := 70.0
const NORMALS := {"n": Vector2(0, -1), "s": Vector2(0, 1), "w": Vector2(-1, 0), "e": Vector2(1, 0)}
const GARAGE_CURB := 0.30
const SOLID_CH := "#S"


## The exposed driveway descends south from its north barrier.
static func garage_barrier(lane: Rect2) -> Rect2:
	return Rect2(lane.position.x + .78, lane.position.y + .365, lane.size.x - 1.56, .07)


## Height of the walkable exterior surface at a point in local Godot metres.
static func outdoor_height(outside: Dictionary, at: Vector2) -> float:
	var terrace: Dictionary = outside.get("terrace", {})
	if terrace.is_empty():
		return 0.0
	var height := float(terrace["height"])
	if at.y >= float(terrace["edge_z"]):
		return height
	var stairs: Dictionary = terrace["stairs"]
	if at.x >= float(stairs["x0"]) and at.x <= float(stairs["x1"]):
		return height * clampf(inverse_lerp(float(stairs["z0"]), float(stairs["z1"]), at.y), 0.0, 1.0)
	return 0.0


static func gate_center(campus: Dictionary, key: String) -> Vector2:
	var g: Dictionary = campus.get("gates", {}).get(key, {})
	return Vector2(g.get("x", 0), g.get("y", 0)) * 2.0


## spiral.js bellReach: the central bell is usable from the top platform within 2.1 m.
## A height tolerance admits the native capsule's floor margin, but not the last flight.
static func bell_reachable(spiral: Dictionary, feet: Vector3) -> bool:
	if absf(feet.y - float(spiral.topH)) > 0.15:
		return false
	var offset := Vector2(feet.x - float(spiral.cx), feet.z - float(spiral.cz))
	if offset.length() < float(spiral.rIn) or offset.length() >= 2.1:
		return false
	var arc := fposmod(offset.angle() - float(spiral.th0) - float(spiral.amax), TAU)
	return arc <= TAU - float(spiral.hole) or is_equal_approx(arc, TAU)


static func yaw_from_ang(ang: float) -> float:
	return wrapf(-ang - PI * 0.5, -PI, PI)


static func ang_from_yaw(yaw: float) -> float:
	return wrapf(-yaw - PI * 0.5, -PI, PI)


static func ang_diff(a: float, b: float) -> float:
	var d := absf(fmod(a - b, TAU))
	return minf(d, TAU - d)


## Scene metres (x, z) -> old world units. `room` is null for the campus outside.
static func to_world(room: Variant, x: float, z: float) -> Vector2:
	if room == null:
		return Vector2(x / U2M, z / U2M)
	return Vector2(float(room["cx"]) + x / U2M, float(room["cy"]) + z / U2M)


static func to_scene(room: Variant, w: Vector2) -> Vector2:
	if room == null:
		return w * U2M
	return Vector2((w.x - float(room["cx"])) * U2M, (w.y - float(room["cy"])) * U2M)


static func tile_at(room: Dictionary, w: Vector2) -> String:
	var c := int(floor((w.x - float(room["ox"])) / float(room["tw"])))
	var r := int(floor((w.y - float(room["oy"])) / float(room["th"])))
	if r < 0 or c < 0 or r >= int(room["rows"]) or c >= int(room["cols"]):
		return "#"
	return String(room["grid"][r]).substr(c, 1)


static func door_key(room: Dictionary, c: int, r: int) -> String:
	return "%s:%d:%d" % [room["id"], c, r]


static func tile_center(room: Dictionary, c: int, r: int) -> Vector2:
	return Vector2(float(room["ox"]) + (c + 0.5) * float(room["tw"]), float(room["oy"]) + (r + 0.5) * float(room["th"]))


## The legacy furniture footprints include both the west-facing desk and its chair.
static func classroom_cell(room: Dictionary, center: Vector2) -> Vector2i:
	return Vector2i((center + Vector2(room.cols, room.rows) * .5 - Vector2(CLASSROOM_DESK_SETBACK, 0)).floor())


## Exported layout coordinates are JSON numbers. Compare tile coordinates numerically.
static func is_handover_podium(campus: Dictionary, world_id: String, tile: Array) -> bool:
	var own: Array = campus.get("own_podium", [])
	return world_id == "teach1" and own.size() == 2 and tile.size() == 2 and int(own[0]) == int(tile[0]) and int(own[1]) == int(tile[1])


## Local footprint of the actual swinging panel; both physics and interaction use it.
static func door_leaf_rect(door: Dictionary, opened: bool) -> Rect2:
	var corners: Array = door["leaf"]["open" if opened else "closed"]
	var start := Vector2(corners[0], corners[1])
	return Rect2(start, Vector2(corners[2], corners[3]) - start)


static func _crosses(rect: Rect2, a: Vector3, b: Vector3) -> bool:
	return AABB(Vector3(rect.position.x, -1, rect.position.y), Vector3(rect.size.x, 2, rect.size.y)).intersects_segment(a, b) != null


## interact.js tileLOS: walls, solid stair cells and closed doors block; the target cell does not.
static func tile_los(room: Dictionary, a: Vector2, b: Vector2, tc: int, tr: int, open_doors: Dictionary) -> bool:
	var d := b - a
	var length := d.length()
	if length < 0.001:
		return true
	var start := to_scene(room, a)
	var end := to_scene(room, b)
	var from := Vector3(start.x, 0, start.y)
	var to := Vector3(end.x, 0, end.y)
	var floor_number := int(room.get("floor", 0)) if room.get("floor") != null else 0
	var thin_walls: bool = room.get("host", "") == "teach" and floor_number >= 1 and floor_number <= 5 and room.has("walls")
	if thin_walls:
		for wall: Dictionary in room.walls:
			var rect := Rect2(wall.x0, wall.z0, wall.x1 - wall.x0, wall.z1 - wall.z0)
			if _crosses(rect, from, to): return false
	var doors: Array = room.get("doors", [])
	for door: Dictionary in doors:
		if not door.has("leaf") or (int(door.c) == tc and int(door.r) == tr): continue
		if _crosses(door_leaf_rect(door, open_doors.has(door.key)), from, to): return false
	var step := maxf(0.5, minf(float(room["tw"]), float(room["th"])) * 0.25)
	var n := int(ceil(length / step))
	for i in range(1, n):
		var p := a + d * (float(i) / n)
		var c := int(floor((p.x - float(room["ox"])) / float(room["tw"])))
		var r := int(floor((p.y - float(room["oy"])) / float(room["th"])))
		if r < 0 or c < 0 or r >= int(room["rows"]) or c >= int(room["cols"]):
			return false
		if c == tc and r == tr:
			continue
		var ch := String(room["grid"][r]).substr(c, 1)
		if ch == "S" or (ch == "#" and not thin_walls):
			return false
		if ch == "=" and not open_doors.has(door_key(room, c, r)):
			var authored := false
			for door: Dictionary in doors:
				if int(door.c) == c and int(door.r) == r:
					authored = door.has("leaf")
					break
			if not authored: return false
	return true


static func tile_visible(room: Dictionary, me: Vector2, hit: Dictionary, open_doors: Dictionary) -> bool:
	var target: Vector2 = hit["w"]
	if tile_los(room, me, target, hit["c"], hit["r"], open_doors):
		return true
	var ox := float(room["tw"]) * 0.42 * (1.0 if me.x > target.x else -1.0)
	var oy := float(room["th"]) * 0.42 * (1.0 if me.y > target.y else -1.0)
	return tile_los(room, me, target + Vector2(ox, 0), hit["c"], hit["r"], open_doors) \
		or tile_los(room, me, target + Vector2(0, oy), hit["c"], hit["r"], open_doors)


## interact.js nearWorld (indoor branch): facing cells first, nearer sideways/behind cells only.
static func near_tile(room: Dictionary, me: Vector2, ang: float, radius: float, open_doors: Dictionary, accepts: Callable = Callable()) -> Dictionary:
	var hits: Array[Dictionary] = []
	var grid: Array = room["grid"]
	# Only targets within reach participate. Keep row-major order for equal scores.
	var origin := Vector2(room["ox"], room["oy"])
	var cell := Vector2(room["tw"], room["th"])
	var lo := Vector2i(((me - origin - Vector2.ONE * radius) / cell).floor()) - Vector2i.ONE
	var hi := Vector2i(((me - origin + Vector2.ONE * radius) / cell).floor())
	for r in range(maxi(0,lo.y),mini(grid.size(),hi.y+1)):
		var row := String(grid[r])
		for c in range(maxi(0,lo.x),mini(row.length(),hi.x+1)):
			var ch := row.substr(c, 1)
			if ch == "#" or ch == ".":
				continue
			var targets: Array[Vector2] = [tile_center(room, c, r)]
			if ch == "=":
				for door: Dictionary in room.get("doors", []):
					if int(door.c) != c or int(door.r) != r or not door.has("leaf"): continue
					var center := door_leaf_rect(door, false).get_center()
					targets[0] = to_world(room, center.x, center.y)
					if open_doors.has(door.key):
						var swung := door_leaf_rect(door, true).get_center()
						targets.append(to_world(room, swung.x, swung.y))
					break
			# Classroom lecterns stand on the seam between this row and the next.
			if ch == "T": targets[0].y += float(room["th"]) * 0.5
			for w: Vector2 in targets:
				var d := me.distance_to(w)
				if d >= radius: continue
				var off := 0.0 if d < 4.0 else ang_diff(atan2(w.y - me.y, w.x - me.x), ang)
				if off > 0.62 and d > 3.0: continue
				hits.append({"ch": ch, "c": c, "r": r, "w": w, "d": d, "score": off * 32.0 + d})
	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] < b["score"])
	for hit: Dictionary in hits:
		if (not accepts.is_valid() or accepts.call(hit)) and tile_visible(room, me, hit, open_doors):
			return hit
	return {}


## interact.js nearWorld (outdoor branch): nearest building door within 70 units.
static func near_building(outside: Dictionary, me: Vector2, entries: Dictionary) -> Dictionary:
	var best := {}
	var best_d := 1e9
	for o: Dictionary in outside["objects"]:
		if o["k"] != "roof" or o.get("door_world") == null or not entries.has(o["id"]):
			continue
		var dw := Vector2(o["door_world"]["x"], o["door_world"]["y"])
		var d := me.distance_to(dw)
		if d < NEAR_BUILDING and d < best_d:
			best_d = d
			best = {"obj": o, "door": dw, "d": d}
	return best


## campus-link/doors.js port(): threshold mid point, outward normal (room coordinates).
static func door_port(room: Dictionary, d: Dictionary) -> Dictionary:
	var edge := String(d["edge"])
	var at := float(d["at"])
	var ox := float(room["ox"])
	var oy := float(room["oy"])
	var x := ox if edge == "w" else (ox + int(room["cols"]) * float(room["tw"]) if edge == "e" else ox + (at + 0.5) * float(room["tw"]))
	var y := oy if edge == "n" else (oy + int(room["rows"]) * float(room["th"]) if edge == "s" else oy + (at + 0.5) * float(room["th"]))
	return {"p": Vector2(x, y), "n": NORMALS[edge]}


static func door_local(port: Dictionary, w: Vector2) -> Vector2:
	var n: Vector2 = port["n"]
	var dd := w - (port["p"] as Vector2)
	return Vector2(dd.x * n.x + dd.y * n.y, -dd.x * n.y + dd.y * n.x) # (along, lat)


static func door_half(d: Dictionary, default_width: float) -> float:
	return float(d.get("width", default_width)) * TTILE * 0.5


static func shift_of(room: Dictionary) -> Vector2:
	var s: Dictionary = room["shift"]
	return Vector2(s["x"], s["y"])


## Local scene metres to the room's ground-level position and orientation on campus.
static func campus_frame(room: Dictionary) -> Transform3D:
	var center := (Vector2(float(room["cx"]), float(room["cy"])) + shift_of(room)) * U2M
	var basis := Basis(Vector3.UP, int(room.get("campus_turn", 0)) * PI * 0.5)
	return Transform3D(basis, Vector3(center.x, float(room.get("outside_ground_y", 0)), center.y))
