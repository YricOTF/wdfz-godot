class_name CampusSpace
extends RefCounted
## One physical campus; region-local coordinates remain the save/rules contract.
## Explicit frames put all ordinary rooms in metres in the same physics world.

const BRIDGES := ["link1_1", "link1", "link1_3", "link1_4", "link2_1", "link2", "link2_3", "link2_4"]
const DORM_HOSTS := ["dormN", "dormS", "dormSpine"]
## The outdoor deck extends 12 cm below its registered walking surface.
const BRIDGE_SLAB_MARGIN := .15
## The orange walk was extended above the original building meshes. On these
## floors the old rails and inner walls sit a full tile behind the facade.
const UPPER_WALK_ROOMS := ["teach3", "teach4", "lab3", "lab4"]
const WALK_INSET := 1.15
const WALK_HEIGHT := 2.4
const DORM_PASSAGES := ["dorm_link1", "dorm_link2", "dorm_link3"]
const SEPARATE := ["dream_top", "lift_dream", "portal_tunnel"] + OtherworldBranch.WORLDS
const SECONDARY_STAIRS := ["stair_admin_e", "stair_lab_e"]
const RESTORE_CLEARANCE := CampusGeometry.PRAD * CampusGeometry.U2M + .02
var frames: Dictionary = {"out": Transform3D.IDENTITY}
var rooms: Dictionary
var outside: Dictionary
var campus: Dictionary


func _init(room_data: Dictionary = {}, out_data: Dictionary = {}, campus_data: Dictionary = {}) -> void:
	rooms = room_data
	outside = out_data
	campus = campus_data
	for id: String in rooms:
		var r: Dictionary = rooms[id]
		if id in SEPARATE or r.get("host", "") == "lift" or r.get("flags", {}).get("stairwell", false): continue
		var rise := 3.0 if r["host"] in DORM_HOSTS else 3.2
		var footprint := CampusGeometry.campus_frame(r)
		footprint.origin.y += maxi(0, int(r.get("floor", 1)) - 1) * rise
		frames[id] = footprint
	for stair: Dictionary in campus.get("stair_layout", []):
		var levels: Array = stair["rooms"]
		var level := levels.find("out") if levels.has("out") else 0
		var port := CampusPortals.stair_port(stair, level, rooms, outside)
		if port.is_empty(): continue
		var parent: Transform3D = frames[levels[level]]
		var p := CampusGeometry.to_scene(rooms.get(levels[level]), port["p"])
		var n: Vector2 = port["n"]
		var basis := Basis(Vector3.UP, -CampusPortals.stair_turn(n))
		var origin := parent * Vector3(p.x - n.x * CampusPortals.THRESHOLD_Z, -level * float(stair["rise"]), p.y - n.y * CampusPortals.THRESHOLD_Z)
		frames[stair["id"]] = Transform3D(parent.basis * basis, origin)
		# The old roof and underground floor use different origins. Their landing
		# must meet the real shaft, not teleport across the building at the door.
		for i in levels.size():
			var id := String(levels[i])
			if id not in ["teach6", "garage1"]: continue
			var door := CampusPortals.stair_port(stair, i, rooms, outside)
			var local := CampusGeometry.to_scene(rooms[id], door["p"])
			var target: Vector3 = frames[stair["id"]] * Vector3(0, i * float(stair["rise"]), CampusPortals.THRESHOLD_Z)
			var floor_basis := frame(id).basis
			frames[id] = Transform3D(floor_basis, target - floor_basis * Vector3(local.x, 0, local.y))
	var lifts := ElevatorModule.new(rooms)
	lifts.reset()
	update_lifts(lifts)


func contains(id: String) -> bool:
	return frames.has(id)


func frame(id: String) -> Transform3D:
	return frames.get(id, Transform3D.IDENTITY)


func global_pose(id: String, pose: Dictionary) -> Dictionary:
	return transform_pose(frame(id), pose)


func local_pose(id: String, pose: Dictionary) -> Dictionary:
	return transform_pose(frame(id).affine_inverse(), pose)


static func transform_pose(t: Transform3D, pose: Dictionary) -> Dictionary:
	var result := pose.duplicate(true)
	var p: Array = pose["position"]
	var at := t * Vector3(p[0], p[1], p[2])
	result["position"] = [at.x, at.y, at.z]
	result["yaw"] = wrapf(float(pose["yaw"]) + t.basis.get_euler().y, -PI, PI)
	return result


func update_lifts(lifts: ElevatorModule, only_host: String = "") -> void:
	for host: String in ElevatorModule.HOSTS:
		if only_host != "" and host != only_host: continue
		var car := "lift_" + host
		var floor_id := host + "1"
		if not rooms.has(car) or not frames.has(floor_id): continue
		var car_f := lifts.frame(car)
		var floor_f := lifts.frame(floor_id)
		if car_f.is_empty() or floor_f.is_empty(): continue
		var a: Vector2 = car_f["out"]
		var b: Vector2 = floor_f["out"]
		var yaw := atan2(a.y, a.x) - atan2(b.y, b.x)
		var basis := Basis(Vector3.UP, yaw)
		var from := CampusGeometry.to_scene(rooms[car], car_f["j"])
		var to := CampusGeometry.to_scene(rooms[floor_id], floor_f["j"])
		var floor_value := float(lifts.lifts.get(host, {}).get("floor", 1))
		if lifts.ride.get("host") == host and lifts.ride.get("phase") == "moving":
			var first := float(lifts.ride["origin"])
			var last := float(lifts.ride["target"])
			var duration := float(ElevatorModule.CFG["travel"]) + absf(last - first) * float(ElevatorModule.CFG["per_floor"])
			floor_value = lerpf(first, last, clampf(1.0 - float(lifts.ride["remaining"]) / duration, 0, 1))
		frames[car] = frame(floor_id) * Transform3D(basis,
			Vector3(to.x, (floor_value - 1) * 3.2, to.y) - basis * Vector3(from.x, 0, from.y))


func local_bounds(id: String) -> Rect2:
	if id == "out":
		var b: Dictionary = outside["bound"]
		return Rect2(Vector2(b["x0"], b["z0"]), Vector2(b["x1"] - b["x0"], b["z1"] - b["z0"]))
	if rooms[id].get("flags", {}).get("stairwell", false): return Rect2(-2.6, -3.6, 5.2, 11.2)
	var r: Dictionary = rooms[id]
	var size := Vector2(float(r["cols"]) * float(r["tw"]), float(r["rows"]) * float(r["th"])) / 9.0
	return Rect2(-size * 0.5, size)


func floor_height(id: String) -> float:
	return 3.0 if rooms.get(id, {}).get("host", "") in DORM_HOSTS else 3.2


func has_building(host: String) -> bool:
	for id: String in frames:
		if rooms.has(id) and rooms[id].get("host") == host: return true
	return false


## At street level only the narrow entry slab and the switchback replace the pavement.
## Cutting the shaft's bounding box also removes the ground beside both door jambs.
func garage_openings() -> Array[Rect2]:
	var shaft := frame("stair_garage")
	return [
		_footprint(shaft, CampusPortals.DOOR_HALF, CampusPortals.THRESHOLD_Z, CampusPortals.SHAFT_FRONT),
		_footprint(shaft, CampusPortals.SHAFT_HALF_WIDTH, CampusPortals.SHAFT_FRONT, CampusPortals.SHAFT_BACK),
	]


static func _footprint(t: Transform3D, half_width: float, front: float, back: float) -> Rect2:
	var a := t * Vector3(-half_width, 0, front)
	var b := t * Vector3(half_width, 0, back)
	return Rect2(Vector2(a.x, a.z), Vector2(b.x - a.x, b.z - a.z)).abs()


## Older saves can have feet below the missing pavement or even below the basement.
## All three regions save floor-relative coordinates. A legitimate basement pose has y near zero.
func garage_resume_pose(id: String, pose: Dictionary) -> Dictionary:
	if id not in ["out", "stair_garage", "garage1"]: return pose
	var p: Array = pose["position"]
	if float(p[1]) >= -0.15: return pose
	var safe := Vector3(0, 0.05, 0) # bottom landing in shaft-local coordinates
	if id == "out":
		# A still-falling player can have moved away from the opening below the school.
		if float(p[1]) >= frame("garage1").origin.y - 0.15 and not stair_bounds("stair_garage").grow(2.0).has_point(Vector2(p[0], p[2])): return pose
		safe = frame("stair_garage") * Vector3(0, 0, CampusPortals.ENTRY_START - 0.75)
		safe.y = 0.05
	elif id == "garage1":
		var spawn: Dictionary = rooms[id]["spawn"]
		safe = Vector3(spawn.scene_x, 0.05, spawn.scene_z)
	var restored := pose.duplicate()
	restored["position"] = [safe.x, safe.y, safe.z]
	return restored


func resume_pose(id: String, pose: Dictionary) -> Dictionary:
	var restored := garage_resume_pose(id, pose)
	if id == "out": return outdoor_resume_pose(restored)
	var stair := CampusPortals.stair_config(campus.get("stair_layout", []), id)
	if stair.has("half_width"):
		var position: Array = restored["position"]
		var limit := CampusPortals.stair_half_width(stair) - CampusGeometry.PRAD * CampusGeometry.U2M - .02
		if absf(float(position[0])) > limit:
			restored = restored.duplicate()
			restored["position"] = [clampf(float(position[0]), -limit, limit), position[1], position[2]]
	var room: Dictionary = rooms.get(id, {})
	if room.get("host") in ["admin", "lab"]:
		restored = _resume_clear_of_furniture(room, restored)
	var retired: Dictionary = room.get("retired_door", {})
	# v0.6.3 opened an approach through the back of teaching floors 1 and 2.
	# Its local coordinates can now fall inside the restored classroom walls.
	if id in ["teach1", "teach2"] and int(room.get("campus_turn", 0)) == 2:
		var pos: Array = restored["position"]
		var p := CampusGeometry.to_world(room, pos[0], pos[2])
		var col := floori((p.x - float(room["ox"])) / float(room["tw"]))
		var row := floori((p.y - float(room["oy"])) / float(room["th"]))
		if Rect2i(56, -1, 3, 20).has_point(Vector2i(col, row)) and (row < 0 or CampusGeometry.tile_at(room, p) == "#"):
			var hall := CampusGeometry.to_scene(room, CampusGeometry.tile_center(room, 55, 18))
			var safe := restored.duplicate()
			safe["position"] = [hall.x, .05, hall.y]
			return safe
	if retired.is_empty(): return restored
	var port := CampusPortals.link_port(rooms, retired, float(retired["width"]))
	var q: Array = restored["position"]
	var here := CampusGeometry.to_world(room, float(q[0]), float(q[2]))
	var normal: Vector2 = port["n"]
	var offset: Vector2 = here - port["p"]
	var depth := offset.dot(normal)
	if depth < -12.0 or depth > 15.0 or absf(offset.dot(normal.orthogonal())) > float(retired["width"]) * 4.5 + CampusGeometry.PRAD:
		return restored
	# The eastern dormitory thresholds now join the wings to the internal
	# passage. A pose already clear of both jambs can resume in place.
	for link: Dictionary in CampusPortals.link_ports(campus.get("campus_link", {}), rooms, id):
		var open: Dictionary = link.self
		if open.n == normal and absf(CampusGeometry.door_local(open, here).y) + CampusGeometry.PRAD <= float(open.half):
			return restored
	# A save made inside the former threshold now sits in masonry. Move it
	# onto the same corridor a step away from the sealed entrance.
	var at := CampusGeometry.to_scene(room, (port["p"] as Vector2) - normal * 15.0)
	var safe := restored.duplicate(true)
	safe["position"] = [at.x, 0.05, at.y]
	return safe


## A saved position can sit inside a desk installed since that run was saved.
static func _resume_clear_of_furniture(room: Dictionary, pose: Dictionary) -> Dictionary:
	var position: Array = pose["position"]
	var at := Vector2(position[0], position[2])
	var feet := float(position[1])
	var blocked: Array[Rect2] = []
	var embedded := false
	for box: Dictionary in room.walls + room.boxes:
		var fitted: bool = box.k == "furniture"
		if fitted and (float(box.y1) <= feet + .02 or float(box.y0) >= feet + CampusGeometry.STANDING_EYE): continue
		var rect := _box_rect(box).grow(RESTORE_CLEARANCE)
		blocked.append(rect)
		embedded = embedded or (fitted and rect.has_point(at))
	if not embedded: return pose
	var nearest := _nearest_clear_floor(room, at, blocked)
	if nearest == at: return pose
	var restored := pose.duplicate()
	restored["position"] = [nearest.x, feet, nearest.y]
	return restored


## A floor item embedded in a newly fitted cabinet cannot be targeted by the
## pickup ray. Restore its location in place so its identity and contents stay paired.
static func resume_ground_items(items: Array, layouts: Dictionary, space: CampusSpace = null) -> void:
	for item: Dictionary in items:
		if item.world=="out" and space!=null:
			var old := {"position":[item.x,item.y,item.z]}
			var fixed := space.outdoor_resume_pose(old)
			if not is_same(old,fixed):
				item.x = fixed.position[0]
				item.y = float(fixed.position[1])-.05
				item.z = fixed.position[2]
			continue
		var room: Dictionary = layouts.get(item["world"], {})
		if room.get("host") not in ["admin", "lab"]: continue
		var at := Vector2(item.x, item.z)
		var pickup_height := float(item.y) + .04
		var embedded: bool = room.boxes.any(func(box: Dictionary) -> bool:
			return box.k == "furniture" and pickup_height >= float(box.y0) and pickup_height < float(box.y1) \
				and _box_rect(box).has_point(at))
		if not embedded: continue
		var blocked: Array[Rect2] = []
		for box: Dictionary in room.walls + room.boxes:
			blocked.append(_box_rect(box).grow(RESTORE_CLEARANCE))
		var nearest := _nearest_clear_floor(room, at, blocked)
		if nearest != at:
			item["x"] = nearest.x
			item["y"] = 0.0
			item["z"] = nearest.y


static func _box_rect(box: Dictionary) -> Rect2:
	return Rect2(box.x0, box.z0, box.x1 - box.x0, box.z1 - box.z0)


static func _nearest_clear_floor(room: Dictionary, at: Vector2, blocked: Array[Rect2]) -> Vector2:
	# Search at 25 cm intervals for the shortest step back onto the same side of
	# the walls. Door states from the save are restored separately.
	var start := CampusGeometry.to_world(room, at.x, at.y)
	var nearest := at
	var distance := INF
	for dz in range(-12, 13):
		for dx in range(-12, 13):
			var offset := Vector2(dx, dz) * .25
			if offset.length_squared() >= distance: continue
			var candidate := at + offset
			if blocked.any(func(rect: Rect2) -> bool: return rect.has_point(candidate)): continue
			var target := CampusGeometry.to_world(room, candidate.x, candidate.y)
			var col := floori((target.x - float(room.ox)) / float(room.tw))
			var row := floori((target.y - float(room.oy)) / float(room.th))
			if CampusGeometry.tile_at(room, target) in ["#", "=", "S"]: continue
			if not CampusGeometry.tile_los(room, start, target, col, row, {}): continue
			nearest = candidate
			distance = offset.length_squared()
	return nearest


## Old outdoor coordinates may now lie inside a relocated ground-floor room.
func outdoor_resume_pose(pose: Dictionary) -> Dictionary:
	var p: Array = pose["position"]
	var at := Vector2(p[0], p[2])
	var scale_m := float(outside["SC"]) * CampusGeometry.U2M
	var blocked_host := ""
	for stair: Dictionary in campus.stair_layout:
		if stair.host in ["teach", "admin", "lab"] and stair_bounds(stair.id).grow(RESTORE_CLEARANCE).has_point(at):
			blocked_host = stair.host
	for host: String in ElevatorModule.HOSTS:
		if frames.has("lift_" + host) and lift_bounds("lift_" + host).grow(RESTORE_CLEARANCE).has_point(at): blocked_host = host
	for building: Dictionary in outside["objects"]:
		if not building.id in ["gear", "admin", "lab", "teach", "dormN", "dormS", "canteen"]: continue
		var plot := Rect2(building.x * scale_m, building.y * scale_m, building.w * scale_m, building.h * scale_m)
		if not plot.grow(-.05).has_point(at) and building.id != blocked_host: continue
		var entrance: Dictionary = building.door_world
		var safe := pose.duplicate(true)
		var point := Vector2(entrance.x, entrance.y) * CampusGeometry.U2M
		safe["position"] = [point.x, CampusGeometry.outdoor_height(outside, point) + .05, point.y]
		return safe
	return pose


## The exterior GLB predates the extra stairs and administrative lift.
## Clear its full solid depth, including trim, before splitting into proxies.
func shaft_openings() -> Array[AABB]:
	var holes: Array[AABB] = []
	for stair: Dictionary in campus.stair_layout:
		if stair.id not in SECONDARY_STAIRS: continue
		for i in stair.rooms.size():
			holes.append(frame(stair.id) * AABB(Vector3(-.85, i * float(stair.rise) + .002, -4.2), Vector3(1.7, 2.298, 3.3)))
	if frames.has("lift_admin"):
		var origin := frame("lift_admin")
		origin.origin.y = frame("admin1").origin.y
		holes.append(origin * AABB(Vector3(-1.03, .001, -2.2), Vector3(2.06, 15.79, 3.06)))
	return holes


static func subtract_rect(rect: Rect2, hole: Rect2) -> Array[Rect2]:
	var cut := rect.intersection(hole)
	if not cut.has_area(): return [rect]
	var parts: Array[Rect2] = []
	for part: Rect2 in [Rect2(rect.position, Vector2(cut.position.x-rect.position.x,rect.size.y)),
		Rect2(Vector2(cut.end.x,rect.position.y), Vector2(rect.end.x-cut.end.x,rect.size.y)),
		Rect2(Vector2(cut.position.x,rect.position.y), Vector2(cut.size.x,cut.position.y-rect.position.y)),
		Rect2(Vector2(cut.position.x,cut.end.y), Vector2(cut.size.x,rect.end.y-cut.end.y))]:
		if part.has_area(): parts.append(part)
	return parts


func stair_bounds(id: String) -> Rect2:
	var stair := CampusPortals.stair_config(campus.get("stair_layout", []), id)
	return _footprint(frame(id), CampusPortals.stair_half_width(stair) + .2, -2.3, 7.3)


## The exporter rounds footprints to four decimals. Cut only the part replaced
## by a real shaft; obstacles which straddle its edge still block on the outside.
func shaft_footprints() -> Array[Rect2]:
	var cuts: Array[Rect2]=[]
	for stair: Dictionary in campus.get("stair_layout", []):
		cuts.append(stair_bounds(stair.id).grow(.001))
	for host: String in ElevatorModule.HOSTS:
		cuts.append(lift_bounds("lift_"+host).grow(.001))
	return cuts


## Fixed shaft walls surround the travelling car. Each landing's floor model
## supplies its own door on the open (-Z) side. Bounds also drive the rendering.
func lift_walls() -> Array[AABB]:
	var walls: Array[AABB]=[]
	for host: String in ElevatorModule.HOSTS:
		var ground:=frame("lift_"+host)
		ground.origin.y=frame(host+"1").origin.y
		var height:=frame(host+"5").origin.y+floor_height(host+"5")-ground.origin.y
		for rect: Rect2 in [Rect2(-1.15,-1.0,.12,1.98),Rect2(1.03,-1.0,.12,1.98),Rect2(-1.03,.86,2.06,.12)]:
			walls.append(ground*AABB(Vector3(rect.position.x,0,rect.position.y),Vector3(rect.size.x,height,rect.size.y)))
	return walls


func lift_bounds(id: String) -> Rect2:
	return _footprint(frame(id), 1.2, -1.0, 1.0)


func cabin_cut(id: String) -> Rect2:
	var lift := ElevatorModule.new(rooms)
	var f := lift.frame(id)
	if f.is_empty() or id.begins_with("lift_"): return Rect2()
	var a := CampusGeometry.to_scene(rooms[id], lift.world(id,-3,-2))
	var b := CampusGeometry.to_scene(rooms[id], lift.world(id,-.5,2))
	return Rect2(a.min(b),(b-a).abs())


func bridge_volumes(bridges: Array = BRIDGES) -> Array[AABB]:
	var result: Array[AABB] = []
	for id: String in bridges:
		if not rooms.has(id): continue
		var rect := local_bounds(id)
		var top := floor_height(id)
		result.append(frame(id) * AABB(Vector3(rect.position.x, -BRIDGE_SLAB_MARGIN, rect.position.y),
			Vector3(rect.size.x, top + BRIDGE_SLAB_MARGIN, rect.size.y)))
	return result


## The visual windows and brickwork can sit just past the physical bridge edge.
## Give every real doorway a narrow overlap into its adjoining building.
func bridge_openings() -> Array[AABB]:
	var openings: Array[AABB] = []
	var config: Dictionary = campus.get("campus_link", {})
	for id: String in BRIDGES + DORM_PASSAGES:
		if not rooms.has(id): continue
		for connection: Dictionary in CampusPortals.link_ports(config, rooms, id):
			var portal: Dictionary = connection.self
			var center := CampusGeometry.to_scene(rooms[id], portal.p)
			var outward: Vector2 = portal.n
			var side := Vector2(-outward.y, outward.x)
			var half := float(portal.half) * CampusGeometry.U2M
			var a := center - side * half - outward * .16
			var b := center + side * half + outward * .28
			var corner := a.min(b)
			var size := (a - b).abs()
			openings.append(frame(id) * AABB(Vector3(corner.x, -.02, corner.y), Vector3(size.x, WALK_HEIGHT + .02, size.y)))
			if id in ["link2_3", "link2_4"] and connection.peer.room.begins_with("teach"):
				# Keep the deck and the paving under the inset gallery rail.
				var peer: Dictionary = connection.peer
				var room: Dictionary = rooms[peer.room]
				var at := CampusGeometry.to_scene(room, peer.p)
				openings.append(frame(peer.room) * walk_opening(at, half))
	return openings


## Both upper walkways meet local south edges, including the rotated teaching block.
static func walk_opening(at: Vector2, half: float) -> AABB:
	return AABB(Vector3(at.x - half, .005, at.y - WALK_INSET),
		Vector3(half * 2, WALK_HEIGHT - .005, WALK_INSET + .06))
