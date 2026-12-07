class_name BagPacking
extends RefCounted
## Shared cell geometry for the inventory rules, save validation and backpack UI.

const COLUMNS := 5
const CAPACITY := 16
const LARGE_CAPACITY := 30
const HANDS := 2
const OLD_CAPACITY := 20
const OLD_RESERVE_START := 25
const LEGACY_STACKS := 9
## Hand cells in a worn pack layout sit between the largest grid and its reserve.
const HAND_CELL_START := 32
const RESERVE_START := 40
const MAX_RESERVE_ITEMS := (OLD_CAPACITY + 1 + LEGACY_STACKS) * 99
const MAX_CELL := RESERVE_START + MAX_RESERVE_ITEMS * 3 * COLUMNS - 1
const FULL_PENALTY_WEIGHT := 5000
const HEAVY_WEIGHT := 3500

## Grams per item, including the empty weight of each backpack.
const WEIGHTS := {
	"card": 6, "phone": 205, "chalk": 9, "map": 32, "key": 42, "torch": 420,
	"brolly": 470, "coat": 750, "pill": 2, "notebook": 340, "pen": 14, "snack": 52,
	"battery": 55, "compass": 180, "metronome": 420, "goggles": 140, "hw": 250,
	"coin": 6, "usb": 12, "watch": 55, "memo": 2, "roomkey": 25, "coil": 780,
	"lens": 240, "vial": 125, "atlas": 560, "elixir": 3, "seal": 2, "leave": 3,
	"paper": 4, "medkit": 680, "small_knife": 72, "top": 55, "archivekey": 30,
	"broadcastkey": 26, "broadcastfuse": 65, "notice_fake": 4, "notice1": 3,
	"notice2": 3, "notice3": 3, "notice4": 3, "schoolbag": 620, "large_schoolbag": 900,
}

const SIZES := {
	"torch": Vector2i(1, 2), "brolly": Vector2i(1, 3), "coat": Vector2i(2, 2),
	"notebook": Vector2i(2, 1), "hw": Vector2i(2, 1), "atlas": Vector2i(2, 1),
	"medkit": Vector2i(2, 1), "metronome": Vector2i(1, 2), "goggles": Vector2i(2, 1),
	"coil": Vector2i(2, 1),
}


static func weight(id: String) -> int:
	return int(WEIGHTS.get(id, 100))


static func footprint(id: String, rotated: bool = false) -> Vector2i:
	var size: Vector2i = SIZES.get(id, Vector2i.ONE)
	return Vector2i(size.y, size.x) if rotated else size


static func columns(capacity: int) -> int:
	if capacity == HANDS: return HANDS
	return 4 if capacity <= CAPACITY + 1 else COLUMNS


static func hand_cell(slot: int, capacity: int) -> int:
	return slot if capacity == HANDS else HAND_CELL_START + slot


static func hand_slot(cell: int, capacity: int) -> int:
	var slot := cell - hand_cell(0, capacity)
	return slot if slot >= 0 and slot < HANDS else -1


static func cell_size(key: String, rotated: bool, capacity: int) -> Vector2i:
	return Vector2i.ONE if capacity == HANDS else footprint(item_id(key), rotated)


static func stack_key(id: String, index: int) -> String:
	return "%s:%d" % [id, index]


static func item_id(key: String) -> String:
	return key.get_slice(":", 0)


static func rect(cell: int, size: Vector2i, width: int = COLUMNS) -> Rect2i:
	@warning_ignore("integer_division")
	return Rect2i(Vector2i(cell % width, cell / width), size)


static func inside(area: Rect2i, capacity: int) -> bool:
	var width := columns(capacity)
	return _inside(area, capacity, width)


static func _inside(area: Rect2i, capacity: int, width: int) -> bool:
	return area.position.x >= 0 and area.position.y >= 0 and area.end.x <= width \
		and (area.end.y - 1) * width + area.end.x <= capacity


static func can_place(positions: Dictionary, key: String, cell: int, rotated: bool, capacity: int) -> bool:
	if cell < 0 or cell >= capacity or (capacity == HANDS and rotated): return false
	var width := columns(capacity)
	var area := rect(cell, cell_size(key, rotated, capacity), width)
	return _inside(area, capacity, width) and _clear(positions, key, area, capacity, width)


static func _clear(positions: Dictionary, key: String, area: Rect2i, capacity: int, width: int) -> bool:
	for other: String in positions:
		if other == key: continue
		var position: Array = positions[other]
		if int(position[0]) >= capacity: continue
		if area.intersects(rect(int(position[0]), cell_size(other, position[1], capacity), width)):
			return false
	return true


static func find_space(positions: Dictionary, key: String, capacity: int) -> Array:
	var size := cell_size(key, false, capacity)
	for cell in capacity:
		if can_place(positions, key, cell, false, capacity): return [cell, false]
		if size.x != size.y and can_place(positions, key, cell, true, capacity): return [cell, true]
	return []


## Existing tiles keep their coordinates. Old saves with excess gear get a
## read-only reserve below the normal grid until those tiles are moved or removed.
static func pack(keys: Array, capacity: int, previous: Dictionary = {}) -> Dictionary:
	var positions := {}
	var width := columns(capacity)
	var reserve := RESERVE_START
	for key: String in keys:
		if previous.has(key):
			var entry: Array = previous[key]
			positions[key] = entry
			if int(entry[0]) >= RESERVE_START:
				reserve = maxi(reserve, rect(int(entry[0]), cell_size(key, entry[1], capacity), width).end.y * width)
	var usable := positions.duplicate()
	for key: String in positions:
		if int(positions[key][0]) >= RESERVE_START: usable.erase(key)
	var pending := keys.filter(func(key: String) -> bool: return not positions.has(key))
	pending.sort_custom(func(a: String, b: String) -> bool:
		var size_a := cell_size(a, false, capacity)
		var size_b := cell_size(b, false, capacity)
		var score_a := size_a.x * size_a.y * COLUMNS + maxi(size_a.x, size_a.y)
		var score_b := size_b.x * size_b.y * COLUMNS + maxi(size_b.x, size_b.y)
		return score_a > score_b if score_a != score_b else a < b)
	for key: String in pending:
		var position := find_space(usable, key, capacity)
		if position.is_empty():
			var size := cell_size(key, false, capacity)
			if reserve % width + size.x > width or size.y > 1 and reserve % width != 0:
				reserve = ceili(float(reserve) / width) * width
			position = [reserve, false]
			reserve += size.x if size.y == 1 else size.y * width
		positions[key] = position
		if int(position[0]) < capacity: usable[key] = position
	return positions


static func validate(positions: Variant, keys: Array, capacity: int, reserve_limit: int = LEGACY_STACKS, old_grid: bool = false, allow_worn_hands: bool = false) -> bool:
	if not positions is Dictionary or positions.size() != keys.size(): return false
	var width := COLUMNS if old_grid else columns(capacity)
	var reserve_start := OLD_RESERVE_START if old_grid else RESERVE_START
	var occupied := {}
	var reserve_count := 0
	for key: String in keys:
		var entry: Variant = positions.get(key)
		if not entry is Array or entry.size() != 2 or not SaveSchema.is_integer(entry[0], 0, MAX_CELL) or not entry[1] is bool:
			return false
		var cell := int(entry[0])
		if capacity == HANDS and (entry[1] or cell >= HANDS): return false
		if not old_grid and capacity != HANDS and hand_slot(cell, capacity) >= 0:
			if not allow_worn_hands or entry[1] or occupied.has(cell): return false
			occupied[cell] = true
			continue
		var area := rect(cell, cell_size(key, entry[1], capacity), width)
		if cell >= reserve_start:
			reserve_count += 1
			if reserve_count > reserve_limit or not _inside(area, MAX_CELL + 1, width): return false
		elif not _inside(area, capacity, width):
			return false
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var index := y * width + x
				if occupied.has(index): return false
				occupied[index] = true
	return true
