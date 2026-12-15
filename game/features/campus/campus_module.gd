class_name CampusModule
extends FeatureModule
## Formal campus rules ported from the Web version (reference wd-fz.github.io@0bf508a):
## door open/close and locks (interact.js, items.js OPENDOORS / DOOR_LOCKS), leaving through
## an exit cell and entering buildings by E (interact.js tryInteract, world.js doEnterRoom /
## doExitRoom / doorWorld), and the seamless campus doors (modules/campus-link/doors.js).
##
## Rules only: the layout dictionaries come in through the constructor (no file access),
## results are returned as plain data and the app performs world switches.

var office := OfficeRecord.fresh()
const STATE_VERSION := 1
## Outdoor destinations from interact.js. Continuous entrances are removed when the layout is loaded.
const ENTRY_ROOMS := {
	"teach": "teach1", "admin": "admin1", "lab": "lab1", "canteen": "canteen1",
	"dormN": "dorm1", "dormS": "dorm4", "garage": "garage1", "garw": "garage1",
	"trash": "trash1", "guard": "guard1", "gear": "gear1", "bell": "bell1",
}
const OPEN_LINES := ["我：门开了。", "我：门开了。合页的声音拖得很长。", "我：门开了。里面比外面冷。"]
## Static prompts for tiles with an action; navigation markers are filtered before picking.
const TILE_HINT := {"?": "翻找纸篓", "H": "躲进柜子", "Q": "看服务器终端", "S": "从楼梯离开", "j": "打开门", "u": "翻看日记",
	"X": "钻进去", "Z": "放开单摆", "C": "开离心机", "N": "看显微镜", "Y": "转地球仪", "p": "弹琴", "U": "撞钟", "A": "看供桌",
	"x": "看挂图", "B": "隔间", "G": "隔间", "w": "洗把脸", "b": "床", "n": "用电脑", "M": "售货机", "k": "看柜台", "t": "看餐桌",
	"V": "看车牌", "D": "使用终端", "K": "看实验台"}

signal door_changed(key: String, open: bool)

var _rooms: Dictionary = {}
var _outside: Dictionary = {}
var _campus: Dictionary = {}
var _open_doors: Dictionary = {}
var _line := 0
var _walk_stair_rooms := {}
var _entry_actions := {}
var _garage_lane := Rect2()
var _observations := {}
## Plate and tried state for the 'V' hint (the garage module).
var car_hint: Callable
## Facility hints and the outdoor rest (the facilities module).
var facility_hint: Callable
var rest_out: Callable
## Classmates blocking a door (the classmates module).
var door_blocked: Callable
var seat_query: Callable
const FACILITY := "ZCNYKQujxUABGMpbktwn"
## Inventory query (items.js hasItem), wired by the app to the bag module.
var has_item := func(_id: String) -> bool: return false


func _init(rooms: Dictionary = {}, outside: Dictionary = {}, campus: Dictionary = {}) -> void:
	_rooms = rooms
	_outside = outside
	_campus = campus
	for box: Dictionary in outside.get("boxes", []):
		if box.get("id") == "garage":
			_garage_lane = Rect2(box.x0, box.z0, float(box.x1) - float(box.x0), float(box.z1) - float(box.z0))
			break
	for stair: Dictionary in _stair_layout():
		for id: String in stair["rooms"]:
			_walk_stair_rooms[id] = true
	for host: String in ENTRY_ROOMS:
		if host != "garw" and not _continuous_host(host):
			_entry_actions[host] = ENTRY_ROOMS[host]


func module_id() -> StringName:
	return &"campus.world"


func state_version() -> int:
	return STATE_VERSION


func reset() -> void:
	office = OfficeRecord.fresh()
	_open_doors.clear()
	_line = 0


func capture() -> Dictionary:
	var keys := _open_doors.keys()
	keys.sort()
	return {"open_doors": keys, "office":office.duplicate()}


func validate(data: Dictionary) -> String:
	if data.has("office") and not OfficeRecord.valid(data.office): return "校园记录无效"
	var keys: Variant = data.get("open_doors")
	if not keys is Array:
		return "开门记录无效"
	for key: Variant in keys:
		if not key is String or not _is_door(key):
			return "开门记录引用了不存在的门：%s" % key
	return ""


func restore(data: Dictionary) -> void:
	office = data.get("office", OfficeRecord.fresh()).duplicate()
	_open_doors.clear()
	for key: String in data["open_doors"]:
		_open_doors[key] = true


func office_day(day: int, run_seed: String, knock: bool=false) -> String:
	var was_open := bool(office.open)
	var text := OfficeRecord.advance(office,day,run_seed,knock)
	if not was_open and office.open:
		for key: String in OfficeRecord.DOORS:
			_open_doors[key] = true
			door_changed.emit(key,true)
	return text


func knows(world_id: String) -> bool:
	return world_id == "out" or _rooms.has(world_id)


func room(world_id: String) -> Variant:
	return _rooms.get(world_id)


func is_open(key: String) -> bool:
	return _open_doors.has(key)


## dreamWake: back at 11:40 every opened door is closed again (OPENDOORS = {}).
## Close one door (the classmates standing in it).
func force_close(key: String) -> void:
	if _open_doors.has(key):
		_open_doors.erase(key)
		door_changed.emit(key, false)


func close_all_doors() -> void:
	for key: String in _open_doors.keys():
		door_changed.emit(key, false)
	_open_doors.clear()


func open_doors() -> Dictionary:
	return _open_doors.duplicate()


func _is_door(key: String) -> bool:
	var parts := key.split(":")
	if parts.size() != 3 or not _rooms.has(parts[0]):
		return false
	for d: Dictionary in _rooms[parts[0]]["doors"]:
		if d["key"] == key:
			return true
	return false


func _campus_doors(room_id: String) -> Array:
	var result: Array = []
	var cfg: Dictionary = _campus.get("campus_doors", {})
	for d: Dictionary in cfg.get("doors", []):
		if room_id.is_empty() or d["room"] == room_id:
			result.append(d)
	return result


func _door_width() -> float:
	return float(_campus.get("campus_doors", {}).get("width", 3))


func _annex() -> float:
	return float(_campus.get("campus_doors", {}).get("annex", 1.5))


func _continuous_host(host: String) -> bool:
	for d: Dictionary in _campus_doors(""):
		if d["host"] == host:
			return true
	return false


## The exported pose of the old start: the player's own seat in teach1, standing up into the aisle
## exactly where world.js leaveSeat puts them (sitting itself is part of the schedule port).
func start_pose() -> Dictionary:
	var start: Dictionary = _rooms[_campus["start_room"]]["start"]["stand"]
	return _pose(Vector2(start["scene_x"], start["scene_z"]), float(start["ang"]))


func start_world() -> String:
	return String(_campus["start_room"])


func default_spawn(room_id: String) -> Dictionary:
	if room_id == "out":
		return {"position": [120.0, 0.05, 222.0], "yaw": 0.0, "pitch": 0.0}
	var s: Dictionary = _rooms[room_id]["spawn"]
	var ang: Variant = s.get("ang")
	return _pose(Vector2(s["scene_x"], s["scene_z"]), PI * 0.5 if ang == null else float(ang))


func _pose(scene: Vector2, ang: float, pitch: float = 0.0, height: float = 0.05) -> Dictionary:
	return {"position": [scene.x, height, scene.y], "yaw": CampusGeometry.yaw_from_ang(ang), "pitch": pitch}


func _stair_layout() -> Array:
	return _campus.get("stair_layout", [])


func is_stairwell(world_id: String) -> bool:
	return not CampusPortals.stair_config(_stair_layout(), world_id).is_empty()


## Stairwell metres: the scene coordinates of a stairwell world are its shaft coordinates.
func stair_surfaces(world_id: String) -> Array[Dictionary]:
	var s := CampusPortals.stair_config(_stair_layout(), world_id)
	if s.is_empty():
		return []
	return CampusPortals.stair_surfaces(s.rooms.size(), float(s.rise), CampusPortals.stair_half_width(s))


## Stair doorways in a floor scene (scene metres): centre, lateral axis and half width.
func stair_doorways(world_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s: Dictionary in _stair_layout():
		var level := (s["rooms"] as Array).find(world_id)
		if level < 0 or world_id == "out":
			continue
		var port := CampusPortals.stair_port(s, level, _rooms, _outside)
		var n: Vector2 = port["n"]
		out.append({"center": CampusGeometry.to_scene(_rooms[world_id], port["p"]), "normal": n, "lateral": Vector2(n.y, -n.x), "half": CampusPortals.DOOR_HALF})
	return out


func link_doorways(world_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for v: Dictionary in CampusPortals.link_ports(_campus.get("campus_link", {}), _rooms, world_id):
		var me: Dictionary = v["self"]
		out.append({"edge": _edge_of(me["n"]), "center": CampusGeometry.to_scene(_rooms[world_id], me["p"]), "half": float(me["half"]) * CampusGeometry.U2M,
			"depth": float(_campus["campus_link"].get("annex", 1.5)) * CampusGeometry.TTILE * CampusGeometry.U2M, "normal": me["n"]})
	return out


func _edge_of(n: Vector2) -> String:
	if n.y < 0:
		return "n"
	if n.y > 0:
		return "s"
	return "w" if n.x < 0 else "e"


## Stairwell walk (stairwell.js moved/enter/exit) and corridor bridges (link.js cross).
func _portal_crossing(world_id: String, pose: Dictionary, ang: float) -> Dictionary:
	var p: Array = pose["position"]
	var pitch := float(pose["pitch"])
	var layout := _stair_layout()
	var s := CampusPortals.stair_config(layout, world_id)
	if not s.is_empty():
		var q := Vector2(float(p[0]), float(p[2]))
		var y := float(p[1])
		var rise := float(s["rise"])
		var level := int(round(y / rise))
		if q.y < CampusPortals.EXIT_Z and absf(y - level * rise) < CampusPortals.LEVEL_TOLERANCE and level >= 0 and level < (s["rooms"] as Array).size():
			var port := CampusPortals.stair_port(s, level, _rooms, _outside)
			var w := CampusPortals.from_shaft(port, q)
			var target := String(port["scene"])
			var room_data: Variant = null if target == "out" else _rooms[target]
			return {"world": target, "pose": _pose(CampusGeometry.to_scene(room_data, w), ang + CampusPortals.stair_turn(port["n"]), pitch), "seamless": true}
		return {}
	var room_data2: Variant = null if world_id == "out" else _rooms.get(world_id)
	var me := CampusGeometry.to_world(room_data2, float(p[0]), float(p[2]))
	var a := CampusPortals.stair_portal_at(layout, world_id, me, _rooms, _outside)
	if not a.is_empty() and (a["q"] as Vector2).y > CampusPortals.ENTER_Z:
		var sp: Dictionary = a["s"]
		var q2: Vector2 = a["q"]
		var h := int(a["level"]) * float(sp["rise"])
		return {"world": sp["id"], "pose": _pose(q2, ang - CampusPortals.stair_turn(a["port"]["n"]), pitch, h + 0.05), "seamless": true}
	if world_id == "out":
		if _at_garage_gate(p, 0.0):
			return {"world": "garage1", "pose": default_spawn("garage1"), "seamless": false}
		return {}
	if world_id == "garage1" and _garage_lane.has_area() and CampusGeometry.tile_at(room_data2, me) == "O":
		return _garage_driveway_exit(ang, pitch)
	for v: Dictionary in CampusPortals.link_ports(_campus.get("campus_link", {}), _rooms, world_id):
		var me_port: Dictionary = v["self"]
		var lq := CampusGeometry.door_local(me_port, me)
		if lq.x > 0.0 and absf(lq.y) < float(me_port["half"]):
			var t := CampusPortals.link_between(me_port, v["peer"])
			var dest := CampusPortals.link_apply(t, me)
			var peer_room: Dictionary = _rooms[v["peer"]["room"]]
			return {"world": v["peer"]["room"], "pose": _pose(CampusGeometry.to_scene(peer_room, dest), ang + float(t["phi"]), pitch), "seamless": true}
	return {}


func _garage_driveway_exit(_ang: float, pitch: float) -> Dictionary:
	var street := Vector2(_garage_lane.get_center().x, _garage_lane.position.y - .9)
	return {"world": "out", "pose": _pose(street, -PI * .5, pitch), "seamless": false}


func _at_garage_gate(p: Array, reach: float) -> bool:
	if not _garage_lane.has_area() or not _rooms.has("garage1") or absf(p[1]) >= .4: return false
	var gate := CampusGeometry.garage_barrier(_garage_lane)
	var from_curb := minf(float(p[0]) - _garage_lane.position.x, _garage_lane.end.x - float(p[0]))
	return float(p[2]) <= gate.end.y and float(p[2]) >= _garage_lane.position.y - reach and from_curb >= CampusGeometry.GARAGE_CURB + CampusGeometry.PRAD * CampusGeometry.U2M


func _outdoor_entry(me: Vector2, p: Array) -> Dictionary:
	var near := CampusGeometry.near_building(_outside, me, _entry_actions)
	if not near.is_empty() and near.obj.id == "garage" and not _at_garage_gate(p, 3.0): return {}
	return near


## Seamless door crossing after a movement step (campus-link/doors.js cross()).
## Returns {"world": id, "pose": pose} or an empty dictionary.
func crossing(world_id: String, pose: Dictionary) -> Dictionary:
	var p: Array = pose["position"]
	var ang := CampusGeometry.ang_from_yaw(float(pose["yaw"]))
	var portal := _portal_crossing(world_id, pose, ang)
	if not portal.is_empty():
		return portal
	if is_stairwell(world_id):
		return {}
	var inside := world_id != "out"
	var list := _campus_doors(world_id) if inside else _campus_doors("")
	var point := Vector3(p[0], p[1], p[2])
	for d: Dictionary in list:
		var r: Dictionary = _rooms[d["room"]]
		var frame := CampusGeometry.campus_frame(r)
		var inverse := frame.affine_inverse()
		var port := CampusGeometry.door_port(r, d)
		var local := point if inside else inverse * point
		var me := CampusGeometry.to_world(r, local.x, local.z)
		var q := CampusGeometry.door_local(port, me)
		if absf(q.y) >= CampusGeometry.door_half(d, _door_width()):
			continue
		if inside and q.x > 0.0:
			return {"world": "out", "pose": CampusSpace.transform_pose(frame, pose), "seamless": true}
		if not inside and q.x < 0.0 and q.x > -_annex() * CampusGeometry.TTILE:
			return {"world": d["room"], "pose": CampusSpace.transform_pose(inverse, pose), "seamless": true}
	return {}


## GATE_HINT: the gate within 70 units of a campus position (north, west, south).
func gate_at(w: Vector2) -> String:
	var gates: Dictionary = _campus.get("gates", {})
	for key: String in ["n", "w", "s"]:
		if gates.has(key) and Vector2(float(gates[key]["x"]) * 2.0, float(gates[key]["y"]) * 2.0).distance_to(w) < 70.0:
			return key
	return ""


## Intersect the visible leaf, including its outer edges after swinging open.
func aimed_door(world_id: String, pose: Dictionary, eye_height: float = CampusGeometry.STANDING_EYE) -> Dictionary:
	var room_data: Dictionary = _rooms.get(world_id, {})
	if room_data.is_empty(): return {}
	var p: Array = pose.position
	var eye := Vector3(p[0], p[1] + eye_height, p[2])
	var direction := Basis.from_euler(Vector3(pose.pitch, pose.yaw, 0)) * Vector3.FORWARD
	var reach := CampusGeometry.NEAR_ROOM * CampusGeometry.U2M
	var nearest := reach
	var target := {}
	for door: Dictionary in room_data.get("doors", []):
		if not door.has("leaf"): continue
		var rect := CampusGeometry.door_leaf_rect(door, is_open(door.key))
		if not rect.grow(reach).has_point(Vector2(eye.x, eye.z)): continue
		var leaf := AABB(Vector3(rect.position.x, .01, rect.position.y), Vector3(rect.size.x, 2.04, rect.size.y))
		var hit: Variant = leaf.intersects_segment(eye, eye + direction * nearest)
		if hit == null: continue
		var me := CampusGeometry.to_world(room_data, eye.x, eye.z)
		var at := CampusGeometry.to_world(room_data, hit.x, hit.z)
		if not CampusGeometry.tile_los(room_data, me, at, int(door.c), int(door.r), _open_doors): continue
		nearest = eye.distance_to(hit)
		target = {"ch": "=", "c": door.c, "r": door.r, "w": at, "d": nearest / CampusGeometry.U2M}
	return target


func door_hint(world_id: String, hit: Dictionary) -> String:
	var key := CampusGeometry.door_key(_rooms[world_id], hit.c, hit.r)
	if key in OfficeRecord.DOORS and not office.open and not is_open(key): return "敲门"
	var locks: Dictionary = _campus.get("door_locks", {})
	if locks.has(key) and not has_item.call(String(locks[key].item)): return "开门（锁着）"
	return "关门" if is_open(key) else "开门"


func use_door(world_id: String, pose: Dictionary, hit: Dictionary) -> Dictionary:
	var r: Dictionary = _rooms[world_id]
	return _toggle_door(r, hit, CampusGeometry.to_world(r, pose.position[0], pose.position[2]))


## One target for the HUD, the use button and co-op reservations. A walk-through
## doorway or a decorative prop must never mask an actionable tile behind it.
func interaction_hit(world_id: String, pose: Dictionary) -> Dictionary:
	if not _rooms.has(world_id) or is_stairwell(world_id):
		return {}
	var room: Dictionary = _rooms[world_id]
	var p: Array = pose["position"]
	var me := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var spiral: Dictionary = _campus.get("spiral", {})
	if world_id == spiral.get("room") and float(p[1]) > 0.15:
		if CampusGeometry.bell_reachable(spiral, Vector3(p[0], p[1], p[2])):
			var bell := CampusGeometry.to_world(room, spiral.cx, spiral.cz)
			var col := floori((bell.x - float(room.ox)) / float(room.tw))
			var row := floori((bell.y - float(room.oy)) / float(room.th))
			return {"ch": "U", "c": col, "r": row, "w": bell}
		return {} # The altar and the exit are on the ground floor.
	var door := aimed_door(world_id, pose)
	if not door.is_empty(): return door
	var ang := CampusGeometry.ang_from_yaw(float(pose["yaw"]))
	return CampusGeometry.near_tile(room, me, ang, CampusGeometry.NEAR_ROOM, _open_doors, _tile_actionable.bind(room))


func _tile_actionable(hit: Dictionary, room: Dictionary) -> bool:
	var ch := String(hit["ch"])
	match ch:
		"!": return room.id=="admin2" and office.open and not office.note
		"S": return not _walk_stair_rooms.has(room.id) and room.get("exit_world") != null
		"O": return not _exit_is_open(room, hit.w) and (room.get("exit_world") != null or int(room.get("floor", 0)) > 1)
		"d": return CampusLoot.is_student_desk(room, int(hit.c), int(hit.r)) \
			or (seat_query.is_valid() and not seat_query.call(room.id, int(hit.c), int(hit.r)).is_empty())
		"R": return CampusLoot.is_identity_shelf(room, int(hit.c), int(hit.r))
	return ch in ["=", "J", "P", "T"] or TILE_HINT.has(ch)


## Prompt shown for the current spot.
func observations(world_id: String) -> Array:
	if not _observations.has(world_id):
		_observations[world_id] = CampusObservations.sites(world_id, room(world_id), _stair_layout(), _outside)
	return _observations[world_id]


func observation_at(world_id: String, pose: Dictionary) -> Dictionary:
	return CampusObservations.target(observations(world_id), world_id, room(world_id), pose, _open_doors)


func hint(world_id: String, pose: Dictionary) -> String:
	return interaction_prompt(world_id, pose).text


func _server_gap(world_id: String, pose: Dictionary) -> bool:
	if world_id != "lab3": return false
	var room: Dictionary = _rooms["lab3"]
	var spot := CampusGeometry.to_scene(room, CampusGeometry.tile_center(room, 42, 12))
	var p: Array = pose["position"]
	var facing := Basis(Vector3.UP, float(pose["yaw"])) * Vector3.FORWARD
	var gap := spot - Vector2(p[0], p[2])
	return gap.length() <= 1.25 and (gap.length() < .35 or gap.normalized().dot(Vector2(facing.x, facing.z)) >= .48)


func interaction_prompt(world_id: String, pose: Dictionary, cooperative: bool = false) -> Dictionary:
	var site := observation_at(world_id, pose)
	if not site.is_empty(): return {"text": "查看" + String(site.title), "reading": true}
	if _server_gap(world_id, pose): return {"text": "查看服务器后方的缝隙"}
	return {"text": _ordinary_hint(world_id, pose, cooperative)}


func _ordinary_hint(world_id: String, pose: Dictionary, cooperative: bool) -> String:
	var p: Array = pose["position"]
	if world_id == "out":
		var here_w := CampusGeometry.to_world(null, float(p[0]), float(p[2]))
		var nb := _outdoor_entry(here_w, p)
		if nb.is_empty():
			var act := String(rest_out.call(here_w)) if rest_out.is_valid() else ""
			if act != "":
				return FacilitiesModule.rest_hint(act, cooperative)
			var gate := gate_at(here_w)
			return RoutesModule.gate_name(gate) if gate != "" else ""
		return "进入 " + String(nb["obj"]["name"])
	var hit := interaction_hit(world_id, pose)
	if hit.is_empty():
		return ""
	var r: Dictionary = _rooms[world_id]
	var ch := String(hit["ch"])
	if ch=="!": return "取下便条"
	if ch in ["P", "d"] and seat_query.is_valid():
		var seat: Dictionary = seat_query.call(world_id, int(hit["c"]), int(hit["r"]))
		if not seat.is_empty(): return "座位有人" if seat["occupied"] else ("坐到自己的座位" if seat["own"] else "坐下（队友座位）")
	if CampusLoot.is_student_desk(r, int(hit.c), int(hit.r)): return "翻找抽屉"
	if CampusLoot.is_identity_shelf(r, int(hit.c), int(hit.r)): return "翻找线索"
	if FACILITY.contains(ch) and facility_hint.is_valid():
		var fh := String(facility_hint.call(r, ch))
		if fh != "":
			return fh
	match ch:
		"=":
			return door_hint(world_id, hit)
		"J":
			return "走向门" if world_id == "lift_dream" else "电梯"
		"P":
			var own: Dictionary = _campus.get("own_seat", {})
			return "坐到自己的座位" if world_id == own.get("room") and int(hit["c"]) == int(own.get("col", -1)) and int(hit["r"]) == int(own.get("row", -1)) else "坐下（非本人座位）"
		"T":
			if CampusGeometry.is_handover_podium(_campus, world_id, [hit["c"], hit["r"]]):
				return "看移交单"
			return "看讲台"
		"D":
			return "门禁管理终端" if world_id == "lab3" else "使用终端"
		"K":
			return "看办公桌" if r.get("host") == "admin" else "看实验台"
		"k":
			return "查看值班台" if r.get("host") == "guard" else "看柜台"
		"O":
			return "查看封住的窗户" if int(r.get("floor", 0)) > 1 else "出去"
		"V":
			return car_hint.call(int(hit["c"]), int(hit["r"])) if car_hint.is_valid() else "看车牌"
	return String(TILE_HINT.get(ch, ""))


func _exit_is_open(r: Dictionary, w: Vector2) -> bool:
	for d: Dictionary in _campus_doors(r["id"]):
		var q := CampusGeometry.door_local(CampusGeometry.door_port(r, d), w)
		if q.x > -CampusGeometry.TTILE and q.x <= 0.0 and absf(q.y) < CampusGeometry.door_half(d, _door_width()):
			return true
	return false


## Press E without a physical interactable in front (interact.js tryInteract, ported branches).
## Returns {"notice": String, "travel": {"world", "pose"}?, "door": {"key", "open"}?}.
func interact_at(world_id: String, pose: Dictionary) -> Dictionary:
	var site := observation_at(world_id, pose)
	if not site.is_empty(): return {"observation": site}
	if _server_gap(world_id, pose): return {"identity_gap": true}
	var p: Array = pose["position"]
	var ang := CampusGeometry.ang_from_yaw(float(pose["yaw"]))
	if world_id == "out":
		var me := CampusGeometry.to_world(null, float(p[0]), float(p[2]))
		var nb := _outdoor_entry(me, p)
		if nb.is_empty():
			var act := String(rest_out.call(me)) if rest_out.is_valid() else ""
			if act != "":
				return {"notice": "", "rest": act}
			var gate := gate_at(me)
			if gate != "":
				return {"notice": "", "gate": gate}
			return {"notice": ""}
		var target := String(_entry_actions[nb["obj"]["id"]])
		return {"notice": String(_rooms[target]["name"]), "travel": {"world": target, "pose": default_spawn(target)}}
	var hit := interaction_hit(world_id, pose)
	if hit.is_empty():
		return {"notice": ""}
	var r: Dictionary = _rooms[world_id]
	var me_in := CampusGeometry.to_world(r, float(p[0]), float(p[2]))
	if hit["ch"] in ["P", "d"] and seat_query.is_valid():
		var seat: Dictionary = seat_query.call(world_id, int(hit["c"]), int(hit["r"]))
		if not seat.is_empty(): return {"notice": "这个座位已经有人了。"} if seat["occupied"] else {"seat": [hit["c"], hit["r"]]}
	if CampusLoot.is_student_desk(r, int(hit.c), int(hit.r)) or CampusLoot.is_identity_shelf(r, int(hit.c), int(hit.r)):
		return {"search": [hit.c, hit.r]}
	match hit["ch"]:
		"=":
			return _toggle_door(r, hit, me_in)
		"O":
			if world_id == "garage1" and _garage_lane.has_area():
				return {"notice": "武大附中 · 校园", "travel": _garage_driveway_exit(ang, float(pose["pitch"]))}
			var floor_value: Variant = r.get("floor")
			if floor_value != null and int(floor_value) > 1:
				return {"notice": "我：这是%d楼。这边的窗子封死了。" % int(floor_value)}
			var exit: Variant = r.get("exit_world")
			if exit == null:
				return {"notice": ""}
			var outside_pos := Vector2(exit["x"], exit["y"])
			return {"notice": "武大附中 · 校园", "travel": {"world": "out", "pose": _pose(CampusGeometry.to_scene(null, outside_pos), ang, float(pose["pitch"]))}}
		"J":
			return {"notice": "", "elevator": true}
		"P":
			return {"notice": "", "seat": [hit["c"], hit["r"]]}
		"D":
			return {"notice": "", "terminal": true, "cell": [hit.c, hit.r]}
		"!":
			return {"notice":"", "office_note":true}
		"?":
			return {"notice":"", "paper_bin":true}
		"X":
			return {"notice": "", "trash": true}
		"V":
			return {"notice": "", "car": [hit["c"], hit["r"]]}
		"H":
			return {"notice": "", "hide": [hit["c"], hit["r"]]}
		"T":
			return {"notice": "", "podium": [hit["c"], hit["r"]]}
		"S":
			var ex: Variant = r.get("exit_world")
			if ex == null:
				return {"notice": ""}
			return {"notice": "武大附中 · 校园", "travel": {"world": "out", "pose": _pose(CampusGeometry.to_scene(null, Vector2(ex["x"], ex["y"])), ang, float(pose["pitch"]))}}
	if FACILITY.contains(String(hit["ch"])):
		return {"notice": "", "facility": [String(hit["ch"]), hit["c"], hit["r"]]}
	return {"notice": ""}


func _toggle_door(r: Dictionary, hit: Dictionary, me: Vector2) -> Dictionary:
	var key := CampusGeometry.door_key(r, hit["c"], hit["r"])
	# An old save can start inside the room. Always allow egress.
	if key in OfficeRecord.DOORS and not office.open and not is_open(key) and CampusGeometry.to_scene(r,me).y>=5.88:
		return {"notice":"", "office_visit":true}
	if door_blocked.is_valid() and bool(door_blocked.call(String(r["id"]), int(hit["c"]), int(hit["r"]))):
		return {"notice": "我：他们堵在门口。没有人让开。"}
	var locks: Dictionary = _campus.get("door_locks", {})
	if locks.has(key) and not is_open(key) and not has_item.call(String(locks[key]["item"])):
		return {"notice": "我：门锁着。锁孔是圆的，很新。", "toast": "需要「%s」· 校长办公室可能有" % locks[key]["name"]}
	var opening := not is_open(key)
	var position := CampusGeometry.to_scene(r, me)
	for door: Dictionary in r.doors:
		if door.key != key or not door.has("leaf"): continue
		var footprint := CampusGeometry.door_leaf_rect(door, opening)
		if not opening:
			# Keep the occupied swing clear when closing from either side of the frame.
			footprint = footprint.merge(CampusGeometry.door_leaf_rect(door, true))
		var nearest := position.clamp(footprint.position, footprint.end)
		if nearest.distance_squared_to(position) < pow(CampusGeometry.PRAD * CampusGeometry.U2M, 2):
			return {"notice": "我：先让开门口。"}
		break
	if opening:
		_open_doors[key] = true
		var line: String = OPEN_LINES[_line % OPEN_LINES.size()]
		_line += 1
		door_changed.emit(key, true)
		var opened := {"key": key, "open": true}
		if locks.has(key): opened["item"] = String(locks[key]["item"])
		return {"notice": line, "door": opened}
	_open_doors.erase(key)
	door_changed.emit(key, false)
	return {"notice": "", "door": {"key": key, "open": false}}
