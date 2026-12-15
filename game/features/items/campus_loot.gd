class_name CampusLoot
extends RefCounted
## Spatial loot sites on the existing campus layout. Positions are in region metres.

const FURNITURE := "dfRq"
const FLOOR_OFFSETS := [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]


static func sites(room: Dictionary, campus: Dictionary) -> Dictionary:
	var authored: Array = room.get("loot_sites", [])
	if authored.is_empty(): return legacy_sites(room, campus)
	var points := {}
	for entry: Dictionary in authored:
		points[entry.id] = point(entry.point)
	return points


static func point(coords: Array) -> Vector3:
	return Vector3(float(coords[0]), float(coords[1]), float(coords[2]))


static func is_student_desk(room: Dictionary, col: int, row: int) -> bool:
	return room.get("host") == "teach" and tile_is(room, col, row, "d")


static func is_identity_shelf(room: Dictionary, col: int, row: int) -> bool:
	return room.get("id") == "lab3" and tile_is(room, col, row, "R")


static func tile_is(room: Dictionary, col: int, row: int, symbol: String) -> bool:
	var grid: Array = room.get("grid", [])
	return row >= 0 and row < grid.size() and col >= 0 and String(grid[row]).substr(col, 1) == symbol


static func valid_open_sites(opened: Variant, rooms: Dictionary) -> bool:
	if not opened is Dictionary: return false
	for key: Variant in opened:
		if not key is String or not opened[key] is bool or not opened[key]: return false
		var sites_here: Array = rooms.get(key.get_slice(":", 0), {}).get("loot_sites", [])
		if not sites_here.any(func(site: Dictionary) -> bool: return site.id == key and site.has("handle")):
			return false
	return true


static func legacy_sites(room: Dictionary, campus: Dictionary) -> Dictionary:
	var grid: Array = room.get("grid", [])
	var boxes: Array = room.get("boxes", []) + room.get("walls", [])
	var desktops := _classroom_desktops(room, boxes) if room.get("host") == "teach" else {}
	var sites := {}
	var occupied := {}
	for row in grid.size():
		var line := String(grid[row])
		for col in line.length():
			var symbol := line[col]
			var chalk_site: bool = symbol == "T" and room.id == "teach1" and not CampusGeometry.is_handover_podium(campus, room.id, [col, row])
			if not FURNITURE.contains(symbol) and not chalk_site: continue
			var center := CampusGeometry.to_scene(room, CampusGeometry.tile_center(room, col, row))
			var point: Vector3 = desktops.get(Vector2i(col, row), Vector3.INF)
			if not point.is_finite() and is_student_desk(room, col, row):
				point = Vector3(center.x - CampusGeometry.CLASSROOM_DESK_SETBACK, CampusGeometry.CLASSROOM_DESK_TOP, center.y - .20)
			if symbol == "d" and room.get("host") == "admin":
				point = _office_surface(center, boxes)
			if not point.is_finite():
				point = _beside(room, center, boxes, occupied)
			if not point.is_finite(): continue
			occupied[point] = true
			sites[CampusGeometry.door_key(room, col, row)] = point
	return sites


## A drawer recorded before the layout changed can now be a different cell.
## Recover an unclaimed item at the closest usable floor spot for that cell.
static func legacy_position(room: Dictionary, key: String) -> Vector3:
	var parts := key.split(":")
	if parts.size() != 3 or not parts[1].is_valid_int() or not parts[2].is_valid_int(): return Vector3.INF
	var col := int(parts[1])
	var row := int(parts[2])
	if col < 0 or col >= int(room.cols) or row < 0 or row >= int(room.rows): return Vector3.INF
	var at := CampusGeometry.to_scene(room, CampusGeometry.tile_center(room, col, row))
	var boxes: Array = room.get("boxes", []) + room.get("walls", [])
	for distance: int in range(1, 6):
		for direction: Vector2 in FLOOR_OFFSETS:
			var candidate := at + direction * distance
			if CampusGeometry.tile_at(room, CampusGeometry.to_world(room, candidate.x, candidate.y)) != ".": continue
			if not boxes.any(func(box: Dictionary) -> bool: return _footprint(box).grow(.22).has_point(candidate)):
				return Vector3(candidate.x, 0, candidate.y)
	return Vector3.INF


static func _classroom_desktops(room: Dictionary, boxes: Array) -> Dictionary:
	var desktops := {}
	for box: Dictionary in boxes:
		if box.k != "foot" or float(box.z1) - float(box.z0) <= .7: continue
		var center := _footprint(box).get_center()
		var cell := CampusGeometry.classroom_cell(room, center)
		var tile := CampusGeometry.tile_center(room, cell.x, cell.y)
		if CampusGeometry.tile_at(room, tile) != "d": continue
		# The near side of the desktop already carries classroom decorations.
		desktops[cell] = Vector3(center.x - CampusGeometry.CLASSROOM_DESK_SETBACK, CampusGeometry.CLASSROOM_DESK_TOP, center.y - .20)
	return desktops


static func _office_surface(center: Vector2, boxes: Array) -> Vector3:
	# The redesigned offices export real furniture heights. Use their table
	# surfaces, but don't place items inside tall cabinets or behind a monitor.
	var height := 0.0
	for box: Dictionary in boxes:
		if _footprint(box).has_point(center):
			if not box.has("y1"): return Vector3.INF
			height = maxf(height, float(box.y1))
	return Vector3(center.x, height, center.y) if height >= .72 and height <= .9 else Vector3.INF


static func _beside(room: Dictionary, center: Vector2, boxes: Array, occupied: Dictionary) -> Vector3:
	# Some legacy cabinets/racks use a full-height collision box. Their loot
	# sits on the adjacent floor so both the model and pickup ray stay outside it.
	for offset: Vector2 in FLOOR_OFFSETS:
		var tile := center + offset
		if CampusGeometry.tile_at(room, CampusGeometry.to_world(room, tile.x, tile.y)) != ".": continue
		var at := tile - offset * .18
		var point := Vector3(at.x, 0, at.y)
		if occupied.has(point): continue
		var clear := true
		for box: Dictionary in boxes:
			if _footprint(box).grow(.15).has_point(at):
				clear = false
				break
		if clear: return point
	return Vector3.INF


static func _footprint(box: Dictionary) -> Rect2:
	var corner := Vector2(box.x0, box.z0)
	return Rect2(corner, Vector2(box.x1, box.z1) - corner)
