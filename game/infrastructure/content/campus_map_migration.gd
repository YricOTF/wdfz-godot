class_name CampusMapMigration
extends RefCounted
## Upgrade validated saves in memory. V1 room origins are unchanged. Outdoor meshes,
## world-unit rule points and metre-based actor/item positions each have a different frame.

const V1_LAYOUT := "res://assets/campus/migration/out_v1.json"
const V2_LAYOUT := "res://assets/campus/migration/out_v2.json"
const ALIASES := {"track": "field"}
const GATE_RADIUS := 7.0
const DOOR_RADIUS := 6.5

var _old: Dictionary
var _out: Dictionary
var _plots := {}
var _gates: Dictionary
var _nav: PatrolNav
var _scale: float
var _revision: int
var _room_offsets := {}


func _init(revision: int = 1) -> void:
	_revision = revision
	_old = JSON.parse_string(FileAccess.get_file_as_string(V2_LAYOUT if revision == 2 else V1_LAYOUT))
	_out = CampusData.layout("out")
	_gates = CampusData.campus()["gates"]
	_nav = CampusData.patrol_nav()
	_scale = float(_out["SC"]) * CampusGeometry.U2M
	for plot: Dictionary in _out["objects"]:
		_plots[plot["id"]] = plot
	for id: String in _old.get("rooms", {}):
		var before: Array = _old["rooms"][id]
		var after := CampusData.layout(id)
		_room_offsets[id] = Vector2(after["cx"], after["cy"]) - Vector2(before[0], before[1])


static func single(source: Dictionary) -> Dictionary:
	if source.get("map_version", 1) == SaveSchema.MAP_VERSION:
		return source
	var upgraded := source.duplicate(true)
	CampusMapMigration.new(int(source.get("map_version", 1)))._session(upgraded)
	return upgraded


static func cooperative(source: Dictionary) -> Dictionary:
	if source.get("map_version", 1) == SaveSchema.MAP_VERSION:
		return source
	var migration := CampusMapMigration.new(int(source.get("map_version", 1)))
	var upgraded := source.duplicate(true)
	for actor: Dictionary in upgraded["actors"].values():
		migration._session(actor["session"])
		migration._saved_pose(actor.get("tunnel_return", {}))
		migration._actor_runtime(actor)
	for key: String in ["ground", "stash"]:
		migration._items(upgraded["items"][key])
	migration._patrol(upgraded["patrol"]["patrol"])
	migration._rule_tree(upgraded["patrol"].get("reports", []))
	migration._saved_pose(upgraded["gameplay"].get("radio_job", {}))
	upgraded["map_version"] = SaveSchema.MAP_VERSION
	return upgraded


## Replay rows use half world-units and a scene-table index. Preserve historic
## times, headings, notes and indoor coordinates when displaying an older run.
static func replay(source: Variant) -> Dictionary:
	if not source is Dictionary or int(source.get("v", 0)) != 1: return {}
	var revision: Variant = source.get("map_version", 1)
	if not SaveSchema.is_integer(revision, 1, SaveSchema.MAP_VERSION): return {}
	if revision == SaveSchema.MAP_VERSION: return source
	var upgraded: Dictionary = source.duplicate(true)
	upgraded["map_version"] = SaveSchema.MAP_VERSION
	var scenes: Variant = upgraded.get("scenes", [])
	if not scenes is Array: return upgraded
	var migration := CampusMapMigration.new(int(revision))
	var cache := {}
	var track := RunTrack.decode(String(upgraded.get("track", "")))
	migration._replay_rows(track, scenes, 1, cache)
	migration._replay_rows(upgraded.get("pat", []), scenes, 1, cache)
	migration._replay_rows(upgraded.get("events", []), scenes, 4, cache)
	upgraded["track"] = RunTrack.encode(track)
	return upgraded


func _replay_rows(rows: Variant, scenes: Array, scene_column: int, cache: Dictionary) -> void:
	if not rows is Array: return
	for row: Variant in rows:
		if not row is Array or row.size() <= scene_column + 2 or not SaveSchema.is_integer(row[scene_column], 0, scenes.size() - 1): continue
		var scene := String(scenes[int(row[scene_column])])
		if scene != "out" and not _room_offsets.has(scene): continue
		var x: Variant = row[scene_column + 1]
		var z: Variant = row[scene_column + 2]
		if not SaveSchema.number_in(x, -1e6, 1e6) or not SaveSchema.number_in(z, -1e6, 1e6): continue
		var point := Vector2(x, z)
		if scene == "out" and not cache.has(point):
			cache[point] = (_map_point(point * _scale) / _scale).round()
		var mapped: Vector2 = cache[point] if scene == "out" else (point + (_room_offsets[scene] as Vector2) * .5).round()
		row[scene_column + 1] = int(mapped.x)
		row[scene_column + 2] = int(mapped.y)


func _session(data: Dictionary) -> void:
	var outside: bool = data["world_id"] == "out"
	var modules: Dictionary = data["modules"]
	if outside:
		var chase: Variant = modules.get("garage.world", {}).get("data", {}).get("chase")
		_pose(data["player"], chase is Dictionary)
	elif _revision == 2:
		_east_stair_threshold(data["world_id"], data["player"])
	var inventory: Dictionary = modules.get("items.bag", {}).get("data", {})
	_items(inventory.get("ground", []))
	_patrol(modules.get("patrol.world", {}).get("data", {}))
	var marks: Dictionary = modules.get("campus.marks", {}).get("data", {})
	_rule_tree(marks.get("marks", []))
	_rule_tree(marks.get("last_life"))
	var exchange: Dictionary = modules.get("story.exchange", {}).get("data", {})
	_rule_tree(exchange.get("search", []), true)
	if exchange.get("phase") == "escort" and SaveSchema.number_in(exchange.get("prog"), 0.0, 1e7):
		var route := ExchangeModule.new(_nav, _out, CampusData.campus())
		exchange["prog"] = clampf(float(exchange["prog"]) / float(_old["exchange_length"]), 0.0, 1.0) * route.route_length()
	var anomaly: Dictionary = modules.get("anomaly.world", {}).get("data", {})
	for trace: Variant in anomaly.get("traces", []):
		if trace is Dictionary and trace.get("room") in ["", "out", null]:
			if trace.get("k") == "fence" and SaveSchema.number_in(trace.get("y"), -1e7, 1e7):
				# A mark stays on its stretch of wall even if an old client saved the wrong X units.
				var along := inverse_lerp(_old.bound.z0, _old.bound.z1, float(trace.y) * CampusGeometry.U2M)
				trace.x = AnomalyModule.fence_trace_x(CampusData.campus())
				var z := float(trace.y) * CampusGeometry.U2M
				trace.y = (_v2_z(z) if _revision == 2 else lerpf(_out.bound.z0, _out.bound.z1, clampf(along, 0.0, 1.0))) / CampusGeometry.U2M
				continue
			if trace.get("room") == null:
				trace["room"] = ""
			_rule_tree(trace, true)
	var event: Variant = anomaly.get("an", {}).get("data")
	if event is Dictionary:
		_rule_tree(event, event.get("room", "out" if outside else data["world_id"]) in ["", "out"])
		# A thrown cup's landing is always outdoors, including cups seen from upstairs.
		if anomaly["an"].get("id") == "cup":
			_rule_pair(event, "lx", "ly")
	data["map_version"] = SaveSchema.MAP_VERSION


func _east_stair_threshold(world: String, pose: Dictionary) -> void:
	var campus := CampusData.campus()
	var stair := CampusPortals.stair_config(campus.stair_layout, "stair_teach_e")
	var level: int = stair.rooms.find(world)
	if level < 0: return
	var rooms := CampusData.rooms()
	var fresh := CampusPortals.stair_port(stair, level, rooms, _out)
	# Version 2 used column 6. Keep a save already in the aperture on that landing.
	var old := stair.duplicate()
	old.col = 6
	var previous := CampusPortals.stair_port(old, level, rooms, _out)
	var position: Array = pose["position"]
	var at := CampusGeometry.to_world(rooms[world], float(position[0]), float(position[2]))
	var local := CampusPortals.to_shaft(previous, at)
	if absf(local.x) > CampusPortals.DOOR_HALF or local.y < -3.65 or local.y > -2.3: return
	var next := CampusGeometry.to_scene(rooms[world], CampusPortals.from_shaft(fresh, local))
	pose["position"] = [next.x, position[1], next.y]


func _actor_runtime(actor: Dictionary) -> void:
	var outdoors: bool = actor["session"]["world_id"] == "out"
	if outdoors:
		var runtime: Dictionary = actor.get("runtime", {})
		var plane: Dictionary = runtime.get("story.paper_plane", {}).get("s", {})
		_rule_tree(plane, true)


func _saved_pose(record: Dictionary) -> void:
	if record.get("world") == "out" and record.get("pose") is Dictionary:
		_pose(record["pose"])


func _pose(pose: Dictionary, driving: bool = false) -> void:
	var coords: Array = pose["position"]
	var before := Vector2(coords[0], coords[2])
	var at := _map_point(before)
	var clearance := float(coords[1]) - CampusGeometry.outdoor_height(_old, before)
	# Older driving saves put the body on a detached track at y=400. Its on-campus
	# counterpart is the same north gate used by GameApp._enter_drive().
	if driving and clearance > 100.0:
		at = _safe((CampusGeometry.gate_center(CampusData.campus(), "n") + Vector2(0, 80)) * CampusGeometry.U2M)
	if clearance < -.2 or clearance > 2.0: clearance = .05
	pose["position"] = [at.x, CampusGeometry.outdoor_height(_out, at) + clearance, at.y]


func _items(items: Array) -> void:
	for item: Dictionary in items:
		if item["world"] == "out":
			var before := Vector2(item["x"], item["z"])
			var at := _map_point(before)
			item["x"] = at.x
			item["y"] += CampusGeometry.outdoor_height(_out, at) - CampusGeometry.outdoor_height(_old, before)
			item["z"] = at.y
		elif item["world"] == "stair_teach_e":
			var stair := CampusPortals.stair_config(CampusData.campus().stair_layout, "stair_teach_e")
			var limit := CampusPortals.stair_half_width(stair) - .25
			item["x"] = clampf(float(item["x"]), -limit, limit)


func _patrol(data: Dictionary) -> void:
	if not data.has("pat"):
		return
	var patrol: Dictionary = data["pat"]
	var route: Dictionary = CampusData.patrol_data()["route"]
	var prior_route := 4 if _revision == 2 else 3
	if patrol.get("routeVersion") == prior_route and int(route["routeVersion"]) != prior_route:
		var old_nodes: Array = _old["patrol_targets"]
		var new_nodes: Array = route["nodes"]
		var old_index := clampi(int(patrol["routeIndex"]), 0, old_nodes.size() - 1)
		var estimate := roundi(float(old_index) / float(old_nodes.size() - 1) * (new_nodes.size() - 1))
		var nearest := -1
		for i in new_nodes.size():
			if new_nodes[i] == old_nodes[old_index] and (nearest < 0 or absi(i - estimate) < absi(nearest - estimate)):
				nearest = i
		patrol["routeIndex"] = nearest if nearest >= 0 else estimate
		patrol["routeVersion"] = int(route["routeVersion"])
		patrol["rejoin"] = true
	# Path, sighting and transition points carry their own scene.
	_rule_tree(patrol)


func _rule_tree(value: Variant, inherited_outdoors: bool = false) -> void:
	if value is Array:
		for child: Variant in value:
			_rule_tree(child, inherited_outdoors)
	elif value is Dictionary:
		var outdoors := inherited_outdoors
		var scene := String(value.get("scene", value.get("room", "")))
		if value.has("scene") or value.has("room"):
			outdoors = scene in ["out", ""]
		if outdoors:
			_rule_point(value)
			_rule_pair(value, "warn_x", "warn_y")
			_rule_pair(value, "rx", "ry")
		elif _room_offsets.has(scene) and SaveSchema.number_in(value.get("x"), -1e7, 1e7) and SaveSchema.number_in(value.get("y"), -1e7, 1e7):
			var offset: Vector2 = _room_offsets[scene]
			value["x"] += offset.x
			value["y"] += offset.y
		for child: Variant in value.values():
			if child is Dictionary or child is Array:
				_rule_tree(child, outdoors)


func _rule_pair(point: Dictionary, x_key: String, y_key: String) -> Vector2:
	if not SaveSchema.number_in(point.get(x_key), -1e7, 1e7) or not SaveSchema.number_in(point.get(y_key), -1e7, 1e7):
		return Vector2.INF
	var at := _map_point(Vector2(point[x_key], point[y_key]) * CampusGeometry.U2M)
	point[x_key] = at.x / CampusGeometry.U2M
	point[y_key] = at.y / CampusGeometry.U2M
	return at


func _rule_point(point: Dictionary) -> void:
	if not SaveSchema.number_in(point.get("x"), -1e7, 1e7) or not SaveSchema.number_in(point.get("y"), -1e7, 1e7): return
	var before := Vector2(point["x"], point["y"]) * CampusGeometry.U2M
	var at := _rule_pair(point, "x", "y")
	if at.is_finite():
		for key: String in ["fy", "h", "floor"]:
			if SaveSchema.number_in(point.get(key), -2000, 2000):
				point[key] += CampusGeometry.outdoor_height(_out, at) - CampusGeometry.outdoor_height(_old, before)


func _rect(plot: Dictionary) -> Rect2:
	return Rect2(Vector2(plot["x"], plot["y"]) * _scale, Vector2(plot["w"], plot["h"]) * _scale)


func _map_point(at: Vector2) -> Vector2:
	# A nearby portal takes precedence over a building's footprint. This preserves
	# positions outside the garage door and turns the approach along with a rotated gate.
	for key: String in _old["gates"]:
		var gate: Dictionary = _old["gates"][key]
		var offset := at - Vector2(gate["x"], gate["y"]) * _scale
		if offset.length() <= GATE_RADIUS:
			var fresh: Dictionary = _gates[key]
			var turn := PI * 0.5 if _revision == 1 and key == "s" else 0.0
			return _safe(Vector2(fresh["x"], fresh["y"]) * _scale + offset.rotated(turn))
	if _revision == 2:
		var pavilion := _rect(_old["objects"]["pavilion"])
		if pavilion.has_point(at):
			var built := _rect(_plots["pavilion"])
			return _safe(built.position + (at - pavilion.position) / pavilion.size * built.size)
		return _safe(Vector2(at.x, _v2_z(at.y)))
	var best := Vector2.INF
	var best_distance := INF
	var best_area := INF
	var closest_door := DOOR_RADIUS
	var mapped_door := Vector2.INF
	for id: String in _old["objects"]:
		var next: Dictionary = _plots.get(ALIASES.get(id, id), {})
		if next.is_empty():
			continue
		var previous: Dictionary = _old["objects"][id]
		if previous.get("door_world") is Dictionary and next.get("door_world") is Dictionary:
			var old_door: Dictionary = previous["door_world"]
			var offset := at - Vector2(old_door["x"], old_door["y"]) * CampusGeometry.U2M
			var dist := offset.length()
			if dist < closest_door:
				var new_door: Dictionary = next["door_world"]
				var old_normal: Vector2 = CampusGeometry.NORMALS.get(previous.get("door"), Vector2.RIGHT)
				var new_normal: Vector2 = CampusGeometry.NORMALS.get(next.get("door"), old_normal)
				mapped_door = Vector2(new_door["x"], new_door["y"]) * CampusGeometry.U2M + offset.rotated(old_normal.angle_to(new_normal))
				closest_door = dist
		var former := _rect(previous)
		var edge := at.clamp(former.position, former.end)
		var distance := at.distance_squared_to(edge)
		if distance < best_distance or (is_equal_approx(distance, best_distance) and former.get_area() < best_area):
			var fresh := _rect(next)
			best = fresh.position + (edge - former.position) / former.size * fresh.size + (at - edge)
			best_distance = distance
			best_area = former.get_area()
	return _safe(mapped_door if mapped_door.is_finite() else best)


func _v2_z(z: float) -> float:
	var edge := float(_old["terrace"]["edge_z"])
	var stair := float(_old["terrace"]["stairs"]["z0"])
	var offset_edge := float(_out["terrace"]["edge_z"]) - edge
	var dorm := float(_old["objects"]["dormN"]["y"]) * _scale
	var offset_dorm := float(_plots["dormN"]["y"]) * _scale - dorm
	if z < edge: return z + offset_edge * clampf(inverse_lerp(stair - offset_edge, stair, z), 0.0, 1.0)
	return z + lerpf(offset_edge, offset_dorm, clampf(inverse_lerp(edge, dorm, z), 0.0, 1.0))


func _safe(at: Vector2) -> Vector2:
	var b: Dictionary = _out["bound"]
	at = at.clamp(Vector2(b["x0"], b["z0"]), Vector2(b["x1"], b["z1"]))
	var point := PatrolNav.point("out", at.x / CampusGeometry.U2M, at.y / CampusGeometry.U2M)
	var cell := _nav.cell("out", point)
	if _nav.is_free("out", cell.x, cell.y):
		return at
	var snapped := _nav.snap("out", point)
	if snapped.is_empty():
		var distance := INF
		for node: Dictionary in _nav.nodes.values():
			if node["scene"] != "out":
				continue
			var d := at.distance_squared_to(Vector2(node["x"], node["y"]) * CampusGeometry.U2M)
			if d < distance:
				snapped = node
				distance = d
	return Vector2(snapped["x"], snapped["y"]) * CampusGeometry.U2M
