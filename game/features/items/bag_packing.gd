class_name BagPacking
extends RefCounted
## Shared cell geometry for the inventory rules, save validation and backpack UI.

const COLUMNS := 5
const CAPACITY := 20
const LEGACY_STACKS := 9
const RESERVE_START := CAPACITY + COLUMNS
const MAX_CELL := RESERVE_START + LEGACY_STACKS * 3 * COLUMNS - 1

const SIZES := {
	"torch": Vector2i(1, 2), "brolly": Vector2i(1, 3), "coat": Vector2i(2, 2),
	"notebook": Vector2i(2, 1), "hw": Vector2i(2, 1), "atlas": Vector2i(2, 1),
	"medkit": Vector2i(2, 1), "metronome": Vector2i(1, 2), "goggles": Vector2i(2, 1),
	"coil": Vector2i(2, 1),
}


static func footprint(id: String, rotated: bool = false) -> Vector2i:
	var size: Vector2i = SIZES.get(id, Vector2i.ONE)
	return Vector2i(size.y, size.x) if rotated else size


static func stack_key(id: String, index: int) -> String:
	return "%s:%d" % [id, index]


static func item_id(key: String) -> String:
	return key.get_slice(":", 0)


static func rect(cell: int, size: Vector2i) -> Rect2i:
	@warning_ignore("integer_division")
	return Rect2i(Vector2i(cell % COLUMNS, cell / COLUMNS), size)


static func inside(area: Rect2i, capacity: int) -> bool:
	return area.position.x >= 0 and area.position.y >= 0 and area.end.x <= COLUMNS \
		and (area.end.y - 1) * COLUMNS + area.end.x <= capacity


static func can_place(positions: Dictionary, key: String, cell: int, rotated: bool, capacity: int) -> bool:
	if cell < 0 or cell >= capacity: return false
	var area := rect(cell, footprint(item_id(key), rotated))
	return inside(area, capacity) and _clear(positions, key, area)


static func _clear(positions: Dictionary, key: String, area: Rect2i) -> bool:
	for other: String in positions:
		if other == key: continue
		var position: Array = positions[other]
		if area.intersects(rect(int(position[0]), footprint(item_id(other), position[1]))):
			return false
	return true


static func find_space(positions: Dictionary, key: String, capacity: int) -> Array:
	var size := footprint(item_id(key))
	for cell in capacity:
		if can_place(positions, key, cell, false, capacity): return [cell, false]
		if size.x != size.y and can_place(positions, key, cell, true, capacity): return [cell, true]
	return []


## Existing tiles keep their coordinates. Old saves with excess gear get a
## read-only reserve below the normal grid until those tiles are moved or removed.
static func pack(keys: Array, capacity: int, previous: Dictionary = {}) -> Dictionary:
	var positions := {}
	var reserve := RESERVE_START
	for key: String in keys:
		if previous.has(key):
			var entry: Array = previous[key]
			positions[key] = entry
			if int(entry[0]) >= RESERVE_START:
				reserve = maxi(reserve, rect(int(entry[0]), footprint(item_id(key), entry[1])).end.y * COLUMNS)
	var pending := keys.filter(func(key: String) -> bool: return not positions.has(key))
	pending.sort_custom(func(a: String, b: String) -> bool:
		var size_a := footprint(item_id(a))
		var size_b := footprint(item_id(b))
		var score_a := size_a.x * size_a.y * COLUMNS + maxi(size_a.x, size_a.y)
		var score_b := size_b.x * size_b.y * COLUMNS + maxi(size_b.x, size_b.y)
		return score_a > score_b if score_a != score_b else a < b)
	for key: String in pending:
		var position := find_space(positions, key, capacity)
		if position.is_empty():
			position = [reserve, false]
			reserve += footprint(item_id(key)).y * COLUMNS
		positions[key] = position
	return positions


static func validate(positions: Variant, keys: Array, capacity: int) -> bool:
	if not positions is Dictionary or positions.size() != keys.size(): return false
	var checked := {}
	var reserve_count := 0
	for key: String in keys:
		var entry: Variant = positions.get(key)
		if not entry is Array or entry.size() != 2 or not SaveSchema.is_integer(entry[0], 0, MAX_CELL) or not entry[1] is bool:
			return false
		var cell := int(entry[0])
		var area := rect(cell, footprint(item_id(key), entry[1]))
		if cell >= RESERVE_START:
			reserve_count += 1
			if reserve_count > LEGACY_STACKS or not inside(area, MAX_CELL + 1): return false
		elif not inside(area, capacity):
			return false
		if not _clear(checked, key, area): return false
		checked[key] = entry
	return true
