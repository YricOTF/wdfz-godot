class_name InventoryModule
extends FeatureModule
## Bag, hot slots, campus loot and item use. Uses the original desk and lab loot tables.
##
## Item uses that need unported systems (phone, leave slip, compass, coin, atlas, map, memo,
## umbrella shield, portal materials) answer honestly that they are not ported yet.

signal item_removed(id: String, unit: int)

const STATE_VERSION := 1
const REPEATABLE := ["pill", "snack", "coin", "leave", "medkit", "elixir", "seal", "battery"]
const LEGACY_STACK_SIZE := 99
const DEFAULT_CAPACITY := BagPacking.CAPACITY
const LEGACY_CAPACITY := 8
const STANDARD_PACK := "schoolbag"
const LARGE_PACK := "large_schoolbag"
const PACK_VIOLATION_GAIN := 1.35
const LARGE_PACK_CHANCE := 15 # per thousand stocked sites
const ITEM_READ := ["card", "notebook", "hw", "usb", "key", "roomkey", "metronome", "goggles", "coat", "battery", "chalk", "pen"]
const NOT_PORTED: Array = []
## Dropped items lie where they were put down (user change 2026-11-11; the Web version let them vanish).
const GROUND_MAX := 64
## Pick-up reach in metres (horizontal) and the most a floor may differ (stairs, platforms).
const PICK_REACH := 1.4
## Reach over adjacent classroom desks to the next row of visible loot.
const LOOT_REACH := 2.15
const PICK_RISE := 1.1
## Largest angle (radians) between the view and an item that still counts as looking at it.
const PICK_AIM := 0.62
const LOOT_AIM := 0.21
const PACK_AIM := 0.29

var _rooms: Dictionary = {}
var _campus: Dictionary = {}
var _talents: TalentModule
var _kid: WudaKidModule
var bag: Array = []
## The bag lists item types in display order. A missing quantity means one item.
var counts: Dictionary = {}
var _placements: Dictionary = {}
var hot: Array = [null, null]
var worn_pack := STANDARD_PACK
var pack_uid := ""
var torch_on := false
var brolly_up := false          # USE.brollyShield: persisted with the bag, new runs start closed.
var pill_t := 0.0
var snack_t := 0.0
var desk_used: Dictionary = {}
## Unclaimed items by stable site. Earlier saves identify their drawers by tile.
var pending_loot: Dictionary = {}
var stocked_rooms: Dictionary = {}
var open_loot_sites: Dictionary = {}
var key_miss := 0
var hw_taken := false
## [{id, world, x, y, z}] in scene coordinates (metres); only rooms the app allows (not moving or rebuilt spaces).
var ground: Array = []
var _loot_sites: Dictionary = {}
var _legacy_pickup_sites: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _notices: PackedStringArray = []


func _init(rooms: Dictionary = {}, campus: Dictionary = {}, talents: TalentModule = null, kid: WudaKidModule = null) -> void:
	_rooms = rooms
	_campus = campus
	_talents = talents
	_kid = kid


func module_id() -> StringName:
	return &"items.bag"


func state_version() -> int:
	return STATE_VERSION


func reset() -> void:
	bag = []
	counts = {}
	_placements = {}
	hot = [null, null]
	worn_pack = STANDARD_PACK
	pack_uid = ""
	torch_on = false
	brolly_up = false
	pill_t = 0.0
	snack_t = 0.0
	desk_used = {}
	pending_loot = {}
	stocked_rooms = {}
	open_loot_sites = {}
	_legacy_pickup_sites = {}
	key_miss = 0
	hw_taken = false
	ground = []
	_rng.randomize()
	_notices = PackedStringArray()


func set_seed(value: int) -> void:
	_rng.seed = value


func capture() -> Dictionary:
	return {"bag": bag.duplicate(), "counts": counts.duplicate(), "hot": hot.duplicate(), "positions": placements().duplicate(true), "separate": true,
		"layout": BagPacking.LAYOUT_VERSION, "pack": worn_pack, "pack_uid": pack_uid, "torch": torch_on, "brolly": brolly_up, "pill_t": pill_t, "snack_t": snack_t,
		"desk_used": desk_used.duplicate(), "pending_loot": pending_loot.duplicate(), "key_miss": key_miss,
		"hw_taken": hw_taken, "stocked_rooms": stocked_rooms.duplicate(), "open_loot_sites": open_loot_sites.duplicate(),
		"ground": ground.duplicate(true),
		"rng_seed": str(_rng.seed), "rng_state": str(_rng.state)}


func validate(data: Dictionary) -> String:
	var kind: Variant = data.get("pack", STANDARD_PACK)
	var uid: Variant = data.get("pack_uid", "")
	if not kind is String or (kind != "" and not is_pack(kind)) or not uid is String or uid.length() > 32 or (kind == "" and uid != ""):
		return "书包状态无效"
	var old_grid := not data.has("pack")
	var limit := _snapshot_capacity(data, _kid != null)
	var error := _validate_contents(data, _items(), limit, old_grid, true, _kid != null)
	if not error.is_empty(): return error
	var b: Array = data["bag"]
	var h: Variant = data.get("hot")
	if not h is Array or h.size() != 2:
		return "快捷栏无效"
	for id: Variant in h:
		if id != null and not (id is String and b.has(id)):
			return "快捷栏引用了背包外的物品"
	if not SaveSchema.number_in(data.get("pill_t"), 0, 1000) or not SaveSchema.number_in(data.get("snack_t"), 0, 1000):
		return "物品计时无效"
	if not data.get("desk_used") is Dictionary or not data.get("pending_loot") is Dictionary:
		return "翻找记录无效"
	if not valid_stocked_rooms(data.get("stocked_rooms", {}), _rooms):
		return "物资地点记录无效"
	if not CampusLoot.valid_open_sites(data.get("open_loot_sites", {}), _rooms):
		return "容器状态无效"
	if not String(data.get("rng_state", "")).is_valid_int():
		return "物品随机状态无效"
	return _validate_ground(data.get("ground", []), _items())


static func _validate_contents(data: Dictionary, items: Dictionary, limit: int, old_grid: bool = false,
		allow_worn_hands: bool = false, extra_pocket: bool = false) -> String:
	var separate: Variant = data.get("separate", false)
	if not separate is bool or (data.has("separate") and (not separate or not data.has("positions"))):
		return "背包摆放版本无效"
	if not old_grid and not separate: return "书包格子信息缺失"
	var legacy_layout := not data.has("layout")
	if not legacy_layout and (old_grid or not SaveSchema.is_integer(data["layout"], BagPacking.LAYOUT_VERSION, BagPacking.LAYOUT_VERSION)):
		return "书包摆放版本无效"
	var kinds_limit := items.size() + BagPacking.LEGACY_STACKS if separate else limit + (BagPacking.LEGACY_STACKS if data.has("positions") else 0)
	var extra_hands := BagPacking.HANDS if allow_worn_hands and not old_grid and limit != BagPacking.HANDS else 0
	var pocket_count := int(not legacy_layout and extra_pocket and limit != BagPacking.HANDS)
	var reserve_limit := BagPacking.LEGACY_RESERVE_ITEMS if legacy_layout else BagPacking.MAX_RESERVE_ITEMS
	var units_limit := reserve_limit + limit + extra_hands + pocket_count if separate else LEGACY_STACK_SIZE * limit
	var b: Variant = data.get("bag")
	if not b is Array or b.size() > kinds_limit:
		return "背包无效"
	for id: Variant in b:
		if not id is String or not items.has(id):
			return "背包里有未知物品：%s" % id
	var quantities: Variant = data.get("counts", {})
	if not quantities is Dictionary:
		return "背包数量无效"
	for id: Variant in quantities:
		if not id is String or not allows_copies(id) or b.count(id) != 1 or not SaveSchema.is_integer(quantities[id], 2, units_limit):
			return "背包数量无效"
	if data.has("positions"):
		if not _validate_positions(data, limit, old_grid, allow_worn_hands, extra_pocket): return "背包摆放无效"
	elif _stack_keys(b, quantities, LEGACY_STACK_SIZE).size() > limit:
		return "背包格数超出容量"
	return ""


func _snapshot_capacity(data: Dictionary, extra: bool) -> int:
	if not data.has("positions"): return _legacy_capacity(extra)
	if not data.has("pack"): return BagPacking.OLD_CAPACITY + int(extra)
	var limit := capacity_for(data["pack"])
	return limit + int(not data.has("layout") and extra and limit != BagPacking.HANDS)


func validate_snapshot(modules: Dictionary) -> String:
	if not modules.has("items.bag"): return ""
	var data: Dictionary = modules["items.bag"]["data"]
	var holder := bool(modules.get("story.wuda_kid", {}).get("data", {}).get("on", false))
	var keys := _stack_keys(data["bag"], data.get("counts", {}), LEGACY_STACK_SIZE)
	if data.has("positions"):
		if not _validate_positions(data, _snapshot_capacity(data, holder), not data.has("pack"), true, holder): return "背包摆放无效"
	elif keys.size() > _legacy_capacity(holder):
		return "背包格数超出容量"
	return ""


static func _validate_positions(data: Dictionary, capacity: int, old_grid: bool, allow_worn_hands: bool, extra_pocket: bool) -> bool:
	var separate: bool = data.get("separate", false)
	var keys := _stack_keys(data["bag"], data.get("counts", {}), 1 if separate else LEGACY_STACK_SIZE)
	var legacy_layout := not data.has("layout")
	var reserve_limit := BagPacking.LEGACY_RESERVE_ITEMS if legacy_layout else BagPacking.MAX_RESERVE_ITEMS
	return BagPacking.validate(data["positions"], keys, capacity, reserve_limit if separate else BagPacking.LEGACY_STACKS,
		old_grid, allow_worn_hands, legacy_layout, extra_pocket)


## Older saves have no ground list; a present one must name known items in finite places.
static func _validate_ground(list: Variant, items: Dictionary, max_size: int = GROUND_MAX) -> String:
	if not list is Array or (list as Array).size() > max_size:
		return "地上的物品无效"
	for entry: Variant in list:
		if not entry is Dictionary or not entry.get("id") is String or not entry.get("world") is String or String(entry["world"]).is_empty():
			return "地上的物品无效"
		if is_pack(entry["id"]):
			var contents: Variant = entry.get("contents", {})
			if entry.has("quantity") or not contents is Dictionary: return "书包内容无效"
			if not contents.is_empty():
				if not contents.get("pocket") is bool: return "书包内容无效"
				var size := capacity_for(entry["id"]) + int(not contents.has("layout") and contents["pocket"])
				if not _validate_contents(contents, items, size, false, false, contents["pocket"]).is_empty():
					return "书包内容无效"
		elif not items.has(entry["id"]) or entry.has("contents") or entry.has("units"):
			return "地上的物品无效"
		if entry.has("quantity") and (not allows_copies(entry["id"]) or not SaveSchema.is_integer(entry["quantity"], 2, LEGACY_STACK_SIZE)):
			return "地面物品数量无效"
		for axis: String in ["x", "y", "z"]:
			if not SaveSchema.number_in(entry.get(axis), -100000, 100000):
				return "地上的物品位置无效"
		if entry.has("yaw") and not SaveSchema.number_in(entry["yaw"], -TAU, TAU): return "地面摆放方向无效"
	return ""


static func valid_stocked_rooms(value: Variant, rooms: Dictionary) -> bool:
	if not value is Dictionary or value.size() > rooms.size(): return false
	for id: Variant in value:
		if not rooms.has(id) or value[id] != true: return false
	return true


func restore(data: Dictionary) -> void:
	worn_pack = data.get("pack", STANDARD_PACK)
	pack_uid = data.get("pack_uid", "")
	bag = []
	counts = data.get("counts", {}).duplicate()
	for id: String in data["bag"]:
		if allows_copies(id) and has(id): counts[id] = count(id) + 1
		else: bag.append(id)
	if not data.has("pack"):
		# The remaining units are packed on first use, after the other modules restore.
		_placements = _migrate_positions(data)
	elif not data.has("layout"):
		# Cross-module validation already checked ownership of the legacy extra cell.
		var limit := capacity()
		var old_positions: Dictionary = data["positions"]
		var had_pocket_item := limit != BagPacking.HANDS and old_positions.values().any(func(entry: Array) -> bool:
			return int(entry[0]) == limit)
		_placements = BagPacking.reflow(old_positions, limit, had_pocket_item, true)
	else:
		_placements = data["positions"].duplicate(true)
	_sync_hands()
	if not worn_pack.is_empty() and hot == [null, null]:
		_restore_hot_slots(data["hot"])
	torch_on = bool(data.get("torch", false)) and bag.has("torch")
	brolly_up = bool(data.get("brolly", false)) and bag.has("brolly")
	pill_t = float(data["pill_t"])
	snack_t = float(data["snack_t"])
	desk_used = data["desk_used"].duplicate()
	pending_loot = data["pending_loot"].duplicate()
	stocked_rooms = data.get("stocked_rooms", {}).duplicate()
	open_loot_sites = data.get("open_loot_sites", {}).duplicate()
	_legacy_pickup_sites = {}
	key_miss = int(data.get("key_miss", 0))
	hw_taken = bool(data.get("hw_taken", false))
	ground = data.get("ground", []).duplicate(true)
	_rng.seed = int(String(data.get("rng_seed", "0")))
	_rng.state = int(String(data["rng_state"]))


func _migrate_positions(data: Dictionary) -> Dictionary:
	var converted := {}
	var columns := BagPacking.columns(DEFAULT_CAPACITY)
	var units_per_cell := 1 if data.get("separate", false) else LEGACY_STACK_SIZE
	for old_key: String in data.get("positions", {}):
		var previous: Array = data["positions"][old_key]
		var old_cell := int(previous[0])
		if old_cell >= BagPacking.OLD_RESERVE_START: continue
		var cell := BagPacking.rect(old_cell, Vector2i.ONE).position
		if cell.x >= columns: continue
		var key := BagPacking.stack_key(BagPacking.item_id(old_key), old_key.get_slice(":", 1).to_int() * units_per_cell)
		var next := cell.y * columns + cell.x
		if BagPacking.can_place(converted, key, next, previous[1], DEFAULT_CAPACITY):
			converted[key] = [next, previous[1]]
	return converted


func take_notices() -> PackedStringArray:
	var out := _notices
	_notices = PackedStringArray()
	return out


func _say(text: String) -> void:
	_notices.append(text)


func _items() -> Dictionary:
	return _campus.get("items", {})


func capacity() -> int:
	return capacity_for(worn_pack)


static func capacity_for(kind: String = STANDARD_PACK) -> int:
	if kind.is_empty(): return BagPacking.HANDS
	return BagPacking.LARGE_CAPACITY if kind == LARGE_PACK else DEFAULT_CAPACITY


static func is_pack(id: String) -> bool:
	return id == STANDARD_PACK or id == LARGE_PACK


func extra_pocket() -> bool:
	return not worn_pack.is_empty() and _kid != null and _kid.on


func exposed_pack() -> bool:
	return not worn_pack.is_empty() and not has("leave")


static func pack_entry(id: String, world: String, at: Vector3) -> Dictionary:
	return {"id": id, "world": world, "x": at.x, "y": at.y, "z": at.z}


## The opening starts with empty hands. Starter talents are granted after this.
func start_hands() -> void:
	worn_pack = ""
	pack_uid = ""


## Use the player's seated pose so each member has a bag at their own place.
func seat_pack(world: String, pose: Dictionary, seat_id: String) -> Dictionary:
	var room: Variant = _rooms.get(world)
	if room != null and not seat_id.is_empty():
		var at_seat := CampusGeometry.to_scene(room, CampusGeometry.tile_center(room, seat_id.get_slice(":", 1).to_int(), seat_id.get_slice(":", 2).to_int()))
		# The desk is west-facing. Leave the opposite corner clear for its name card.
		var entry := pack_entry(STANDARD_PACK, world, Vector3(at_seat.x - 0.04, 0.761, at_seat.y + 0.21))
		entry["yaw"] = 0.0
		return entry
	var at: Array = pose["position"]
	var facing := Basis(Vector3.UP, float(pose["yaw"]))
	return pack_entry(STANDARD_PACK, world, Vector3(at[0], at[1], at[2]) + facing * Vector3(0.20, 0.0, -0.47))


func _sync_hands() -> void:
	hot = [null, null]
	var limit := capacity()
	for key: String in _placements:
		var slot := BagPacking.hand_slot(int(_placements[key][0]), limit)
		if slot >= 0: hot[slot] = BagPacking.item_id(key)


## Before physical hands, the saved hot slots only referred to units in the pack.
func _restore_hot_slots(previous: Array) -> void:
	var limit := capacity()
	var used := {}
	for slot in BagPacking.HANDS:
		var id := String(previous[slot]) if previous[slot] != null else ""
		for unit in count(id):
			var key := BagPacking.stack_key(id, unit)
			if used.has(key): continue
			_placements[key] = [BagPacking.hand_cell(slot, limit), false]
			used[key] = true
			break
	_sync_hands()


func _hand_positions(target_capacity: int) -> Dictionary:
	var held := {}
	var limit := capacity()
	var positions := placements()
	for key: String in positions:
		var slot := BagPacking.hand_slot(int(positions[key][0]), limit)
		if slot >= 0: held[key] = [BagPacking.hand_cell(slot, target_capacity), false]
	return held


## Reindex units within one compartment, retaining its placements.
func _contents(positions: Dictionary) -> Dictionary:
	var contents := {"bag": [], "counts": {}, "positions": {}, "separate": true,
		"layout": BagPacking.LAYOUT_VERSION, "pocket": extra_pocket()}
	var finished := {}
	for id: String in bag:
		if finished.has(id): continue
		finished[id] = true
		var amount := 0
		for unit in count(id):
			var key := BagPacking.stack_key(id, unit)
			if not positions.has(key): continue
			contents.positions[BagPacking.stack_key(id, amount)] = positions[key].duplicate()
			amount += 1
		if allows_copies(id):
			if amount > 0: contents.bag.append(id)
			if amount > 1: contents.counts[id] = amount
		else:
			for unit in amount: contents.bag.append(id)
	return contents


func _load_contents(contents: Dictionary) -> void:
	bag = contents["bag"]
	counts = contents["counts"]
	_placements = contents["positions"]


## Returns the original unit keys retained in the two hands for the host's
## ownership ledger. Everything else stays inside the physical bag.
func take_off_pack(world: String, at: Vector3) -> Dictionary:
	if worn_pack.is_empty() or world.is_empty() or not at.is_finite(): return {}
	var kept := _hand_positions(BagPacking.HANDS)
	var phone_key := BagPacking.stack_key("phone", 0)
	if is_bound("phone") and has("phone") and not kept.has(phone_key):
		for slot in BagPacking.HANDS:
			if not kept.values().has([slot, false]):
				kept[phone_key] = [slot, false]
				break
		if not kept.has(phone_key):
			_say("我：先腾出一只手拿随身手机，再放下书包。")
			return {}
	var stored := placements().duplicate()
	for key: String in kept: stored.erase(key)
	var entry := pack_entry(worn_pack, world, at)
	entry["contents"] = _contents(stored)
	if not pack_uid.is_empty(): entry["uid"] = pack_uid
	var carried := _contents(kept)
	for unit in range(count("medkit") - 1, -1, -1):
		if stored.has(BagPacking.stack_key("medkit", unit)): item_removed.emit("medkit", unit)
	start_hands()
	_load_contents(carried)
	_sync_hands()
	torch_on = torch_on and has("torch")
	brolly_up = brolly_up and has("brolly")
	return {"entry": entry, "kept": kept}


func put_on_pack(entry: Dictionary) -> bool:
	if not worn_pack.is_empty():
		_say("我：先把背着的书包放下。")
		return false
	var kind := String(entry["id"])
	if not is_pack(kind): return false
	var capacity_after := capacity_for(kind)
	var pocket_after := _kid != null and _kid.on
	var held := _hand_positions(capacity_after)
	var contents: Dictionary = entry.get("contents", {}).duplicate(true)
	if contents.is_empty(): contents = {"bag": [], "counts": {}, "positions": {}}
	var positions: Dictionary = contents["positions"]
	var legacy_layout := not contents.has("layout")
	if not positions.is_empty() and (legacy_layout or not BagPacking.validate(
			positions, positions.keys(), capacity_after, BagPacking.MAX_RESERVE_ITEMS, false, false, false, pocket_after)):
		positions = BagPacking.reflow(positions, capacity_after, pocket_after, legacy_layout)
		contents["positions"] = positions
	var additions := {}
	for id: String in bag: additions[id] = count(id)
	for id: String in additions:
		var amount := int(contents.counts.get(id, contents.bag.count(id)))
		if amount > 0 and not allows_copies(id):
			_say("我：手里的「%s」包里也有。先腾出手。" % item_name(id))
			return false
		for unit in int(additions[id]):
			var previous := BagPacking.stack_key(id, unit)
			if not held.has(previous): return false
			positions[BagPacking.stack_key(id, amount + unit)] = held[previous]
		if allows_copies(id):
			if amount == 0: contents.bag.append(id)
			if amount + int(additions[id]) > 1: contents.counts[id] = amount + int(additions[id])
		else:
			for unit in int(additions[id]): contents.bag.append(id)
	# A treatment selected in hand can change index when it joins the contents.
	for unit in count("medkit"): item_removed.emit("medkit", unit)
	worn_pack = kind
	pack_uid = String(entry.get("uid", ""))
	_load_contents(contents)
	_sync_hands()
	_say("我：背上了%s。" % item_name(kind))
	return true


func _legacy_capacity(extra_slot: bool) -> int:
	return int(_campus.get("bag_capacity", LEGACY_CAPACITY)) + int(extra_slot)


func _factor(delta: float) -> float:
	return _kid.factor(delta) if _kid != null else 1.0


func item_name(id: String) -> String:
	if id == STANDARD_PACK: return "书包"
	if id == LARGE_PACK: return "大号书包"
	return String(_items().get(id, {}).get("n", id))


func item_text(id: String) -> String:
	return String(_items().get(id, {}).get("d", ""))


func has(id: String) -> bool:
	return bag.has(id)


static func allows_copies(id: String) -> bool:
	return id in REPEATABLE


func count(id: String) -> int:
	return int(counts[id]) if counts.has(id) else bag.count(id)


static func _stack_keys(ids: Array, quantities: Dictionary, units_per_cell: int = 1) -> Array[String]:
	var keys: Array[String] = []
	var copies := {}
	for id: String in ids:
		copies[id] = int(copies.get(id, 0)) + 1
	for id: String in copies:
		var units := int(quantities.get(id, 1)) + int(copies[id]) - 1
		var stacks := ceili(float(units) / units_per_cell) if allows_copies(id) else int(copies[id])
		for index in stacks:
			keys.append(BagPacking.stack_key(id, index))
	return keys


func placements() -> Dictionary:
	var keys := _stack_keys(bag, counts)
	if _placements.size() != keys.size() or not keys.all(func(key: String) -> bool: return _placements.has(key)):
		_placements = BagPacking.pack(keys, capacity(), _placements, extra_pocket())
		_sync_hands()
	return _placements


func move_stack(key: String, cell: int, rotated: bool) -> bool:
	var positions := placements()
	if not positions.has(key) or not BagPacking.can_place(positions, key, cell, rotated, capacity(), extra_pocket()):
		return false
	positions[key] = [cell, rotated]
	_sync_hands()
	return true


func sort_grid() -> void:
	if worn_pack.is_empty(): return
	var keys := _stack_keys(bag, counts)
	var retained := _hand_positions(capacity())
	var positions := placements()
	for key: String in positions:
		if int(positions[key][0]) == BagPacking.POCKET_CELL: retained[key] = positions[key]
	var sorted := BagPacking.pack(keys, capacity(), retained, extra_pocket())
	# Keep a complete existing arrangement if the automatic pass would need extra reserve.
	if _reserve_cells(sorted) <= _reserve_cells(positions) and BagPacking.validate(
			sorted, keys, capacity(), BagPacking.MAX_RESERVE_ITEMS, false, true, false, extra_pocket()):
		_placements = sorted


func _reserve_cells(positions: Dictionary) -> int:
	var total := 0
	for key: String in positions:
		if int(positions[key][0]) >= BagPacking.RESERVE_START:
			var size := BagPacking.footprint(BagPacking.item_id(key))
			total += size.x * size.y
	return total


func slot_count() -> int:
	var total := 0
	var limit := capacity()
	var positions := placements()
	for key: String in positions:
		if limit != BagPacking.HANDS and BagPacking.hand_slot(int(positions[key][0]), limit) >= 0: continue
		var size := BagPacking.cell_size(key, false, limit)
		total += size.x * size.y
	return total


func carried_weight() -> int:
	var total := BagPacking.weight(worn_pack) if not worn_pack.is_empty() else 0
	var seen := {}
	for id: String in bag:
		if seen.has(id): continue
		total += BagPacking.weight(id) * count(id)
		seen[id] = true
	return total


func _weight_fraction(grams: int) -> float:
	return clampf(inverse_lerp(BagPacking.HEAVY_WEIGHT, BagPacking.FULL_PENALTY_WEIGHT, grams), 0.0, 1.0)


func weight_speed() -> float:
	var hand_speed := 1.0
	for id: Variant in hot:
		if id == null: continue
		var grams := BagPacking.weight(String(id))
		hand_speed *= 1.0 - minf(0.06, 0.01 + float(grams) * 0.00003)
	return lerpf(1.0, 0.8, _weight_fraction(carried_weight())) * hand_speed


func weight_recovery() -> float:
	return lerpf(1.0, 0.7, _weight_fraction(carried_weight()))


func _space_for(id: String) -> Array:
	return BagPacking.find_space(placements(), BagPacking.stack_key(id, count(id)), capacity(), extra_pocket())


func can_add(id: String) -> bool:
	return _items().has(id) and (not has(id) or allows_copies(id)) \
		and not _space_for(id).is_empty()


func is_bound(id: String) -> bool:
	return id == "phone" and _talents != null and _talents.has("tech")


## An older save could fill the slot after dropping its phone. The caller
## places the displaced item's exact unit in the world.
func restore_bound_phone() -> Dictionary:
	if not is_bound("phone") or has("phone"): return {}
	var displaced := {}
	var phone_key := BagPacking.stack_key("phone", 0)
	var space := _space_for("phone")
	var positions := placements()
	var limit := capacity()
	if space.is_empty():
		var candidate := positions.duplicate()
		for index in range(bag.size() - 1, -1, -1):
			var id := String(bag[index])
			for unit in count(id):
				var key := BagPacking.stack_key(id, unit)
				var previous: Array = positions[key]
				if int(previous[0]) >= limit: continue
				candidate.erase(key)
				var freed := BagPacking.find_space(candidate, phone_key, limit)
				if not freed.is_empty() and remove(id, unit):
					displaced = {"id": id, "unit": unit}
					space = freed
					break
				candidate[key] = previous
			if not space.is_empty(): break
	# A full grid of single cells may need two adjacent positions. Use an empty
	# hand or the save reserve in that case so recovering the phone costs no items.
	if space.is_empty():
		for slot in BagPacking.HANDS:
			if hot[slot] == null:
				space = [BagPacking.hand_cell(slot, limit), false]
				break
	bag.append("phone")
	if space.is_empty():
		placements()
	else:
		_placements[phone_key] = space
		_sync_hands()
	return displaced


func add(id: String) -> bool:
	if not _items().has(id) or (has(id) and not allows_copies(id)):
		return false
	var space := _space_for(id)
	if space.is_empty():
		var size := BagPacking.footprint(id)
		var reason := "我：两手都拿着东西。" if worn_pack.is_empty() else "我：装不下了。"
		if not worn_pack.is_empty() and size != Vector2i.ONE: reason += "需要 %d×%d 的空位。" % [size.x, size.y]
		_say(reason)
		return false
	var quantity := count(id)
	_placements[BagPacking.stack_key(id, quantity)] = space
	if quantity > 0: counts[id] = quantity + 1
	else: bag.append(id)
	_sync_hands()
	_say("我：拿到了「%s」。" % item_name(id))
	return true


func remove(id: String, unit: int = 0) -> bool:
	var i := bag.find(id)
	var quantity := count(id)
	if i < 0 or is_bound(id) or unit < 0 or unit >= quantity:
		return false
	var positions := placements()
	positions.erase(BagPacking.stack_key(id, unit))
	for index in range(unit + 1, quantity):
		var key := BagPacking.stack_key(id, index)
		positions[BagPacking.stack_key(id, index - 1)] = positions[key]
		positions.erase(key)
	if quantity > 1 and counts.has(id):
		if quantity == 2: counts.erase(id)
		else: counts[id] = quantity - 1
		item_removed.emit(id, unit)
		_sync_hands()
		return true
	bag.remove_at(i)
	item_removed.emit(id, unit)
	_sync_hands()
	if has(id): return true
	if id == "torch":
		torch_on = false
	if id == "brolly":
		brolly_up = false
	return true


## items.js dropSelected: the item is put down. The app then leaves it on the ground (place_on_ground) where
## that is allowed; the unique portal materials can also be taken again from where they were found, so a
## wrong drop cannot cut a route (the app clears the facility flag).
func drop(id: String, unit: int = 0) -> bool:
	if not remove(id, unit):
		return false
	_say("我：我把「%s」放下了。" % item_name(id))
	return true


## Keep bag containers on the ground even if a scripted drop fills the list.
func place_on_ground(id: String, world: String, at: Vector3, quantity: int = 1) -> void:
	if not _items().has(id) or world.is_empty():
		return
	ground.append({"id": id, "world": world, "x": at.x, "y": at.y, "z": at.z})
	if quantity > 1: ground.back()["quantity"] = quantity
	while ground.size() > GROUND_MAX:
		ground.remove_at(ground.find_custom(func(entry: Dictionary) -> bool: return not is_pack(entry["id"])))


## Pick a ground item up through the ordinary bag rules: a full bag or a second copy leaves it where it lies.
func pick_up(index: int) -> String:
	if index < 0 or index >= ground.size():
		return ""
	var id := String(ground[index]["id"])
	if is_pack(id):
		if not put_on_pack(ground[index]): return ""
		ground.remove_at(index)
		return id
	if has(id) and not allows_copies(id):
		_say("我：我已经带着一份「%s」了，这个先留在地上。" % item_name(id))
		return ""
	if not add(id):
		return ""
	var quantity := int(ground[index].get("quantity", 1))
	if quantity <= 1: ground.remove_at(index)
	elif quantity == 2: ground[index].erase("quantity")
	else: ground[index]["quantity"] = quantity - 1
	return id


func set_hot(index: int, id: Variant, unit: int = 0) -> bool:
	if index < 0 or index >= BagPacking.HANDS: return false
	var positions := placements()
	var limit := capacity()
	var target := BagPacking.hand_cell(index, limit)
	var held := _hand_key(index)
	if id == null:
		if worn_pack.is_empty() or held.is_empty(): return false
		var free := BagPacking.find_space(positions, held, limit, extra_pocket())
		if free.is_empty(): return false
		positions[held] = free
	else:
		var key := BagPacking.stack_key(String(id), unit)
		if not positions.has(key): return false
		var previous: Array = positions[key]
		if int(previous[0]) == target: return true
		if not held.is_empty():
			var replacement := previous
			if BagPacking.hand_slot(int(previous[0]), limit) < 0:
				var candidate := positions.duplicate()
				candidate.erase(key)
				replacement = BagPacking.find_space(candidate, held, limit, extra_pocket())
				if replacement.is_empty(): return false
			positions[held] = replacement
		positions[key] = [target, false]
	_sync_hands()
	return true


func _hand_key(index: int) -> String:
	var cell := BagPacking.hand_cell(index, capacity())
	for key: String in _placements:
		if int(_placements[key][0]) == cell: return key
	return ""


func hot_names() -> Array[String]:
	var names: Array[String] = []
	for id: Variant in hot:
		names.append("空" if id == null else item_name(String(id)))
	return names


## Watch item or talent (Talent.capability('clock')); talents are not ported.
func has_clock() -> bool:
	return has("watch")


func snack_active() -> bool:
	return snack_t > 0.0


## items.js inventoryUse.
func use(id: String, tsec: float, unit: int = 0) -> Dictionary:
	if unit < 0 or unit >= count(id):
		return {}
	var nm := item_name(id)
	match id:
		"torch":
			torch_on = not torch_on
			return {"toast": "手电：开" if torch_on else "手电：关"}
		"brolly":
			brolly_up = not brolly_up
			return {"toast": "撑开伞" if brolly_up else "收起伞"}
		"pill":
			pill_t = float(_campus.get("pill", {}).get("sec", 30)) * _factor(0.15)
			remove("pill", unit)
			return {"hand_action": "pill", "notice": "我：药片很苦。手慢慢不抖了。", "toast": "药片咽下去了 · 作用持续 %s 秒" % String.num(pill_t, 3)}
		"snack":
			snack_t = float(_campus.get("stamina", {}).get("snack_sec", 30)) * _factor(0.15)
			remove("snack", unit)
			return {"hand_action": "snack", "notice": "我：甜的。腿一下子轻了。", "toast": "士力架 · %s 秒内移速 ×1.5，疾跑不耗体力" % String.num(snack_t, 3)}
		"watch":
			return {"hand_action": "watch", "notice": "我：现在是 %s。" % SchoolClock.fmt_clock(tsec), "toast": "现在是 " + SchoolClock.fmt_clock(tsec)}
		"elixir":
			return {"notice": "我：留着。没有说明书，可我知道它什么时候该吃——到时候它自己会起作用。"}
		"seal":
			return {"notice": "我：符纸在口袋里很安静。等那个高个子盯上我的时候，它才会动。"}
		"key":
			return {"hand_action": "key", "car_key": true}
		"leave":
			return {"leave": true}
		"phone":
			return {"phone": true}
		"medkit":
			return {"medkit": true}
		"chalk":
			return {"chalk": true}
		"compass", "atlas", "map", "memo", "coil", "lens", "vial":
			return {"facility_item": id}
		"coin":
			return {"coin": true}
	if id == "card":
		return {"hand_action": "card", "notice": "我：%s。%s" % [nm, item_text(id)]}
	if id in ITEM_READ:
		return {"notice": "我：%s。%s" % [nm, item_text(id)]}
	if id in NOT_PORTED:
		return {"notice": "（Godot 版尚未移植「%s」的用法）" % nm}
	return {"notice": "我：%s。%s" % [nm, item_text(id)]}


func use_hot(index: int, tsec: float) -> Dictionary:
	var id: Variant = hot[index] if index >= 0 and index < 2 else null
	if id == null:
		return {"toast": "这只手是空的。"}
	if not has(String(id)):
		hot[index] = null
		return {"toast": "「%s」已经不在了" % item_name(String(id))}
	return use(String(id), tsec, hot_unit(index))


func hot_unit(index: int) -> int:
	return _hand_key(index).get_slice(":", 1).to_int() if index >= 0 and index < BagPacking.HANDS else 0


## Per-step timers: pill restores SAN (handled by the caller), snack wears off.
func step(dt: float) -> float:
	var san_gain := 0.0
	if pill_t > 0.0:
		var pd := minf(dt, pill_t)
		san_gain = float(_campus.get("pill", {}).get("rate", 2)) * pd
		pill_t -= pd
	if snack_t > 0.0:
		snack_t = maxf(0.0, snack_t - dt)
	return san_gain


# ---- loot placed in the scene ----

func _sites_for(world: String) -> Dictionary:
	if not _loot_sites.has(world):
		_loot_sites[world] = CampusLoot.sites(_rooms.get(world, {}), _campus)
	return _loot_sites[world]


## Before a region is shown for the first time, fill a sparse selection of its
## furniture sites. Persist the result so revisits, reloads and other players
## cannot reroll the stock.
func stock_room(world: String, already_owns: Callable = Callable()) -> void:
	if not _rooms.has(world): return
	var room: Dictionary = _rooms[world]
	_align_legacy_route_sites(room)
	if stocked_rooms.has(world): return
	stocked_rooms[world] = true
	var sites := _sites_for(world)
	var free: Array[String] = []
	for key: String in sites:
		if not desk_used.has(key) and not pending_loot.has(key): free.append(key)
	var rng := RandomNumberGenerator.new()
	rng.seed = ("%s:%s" % [_rng.seed, world]).hash()
	var table: Array = _campus.get("lab_loot", {}).get(str(int(room.get("floor", 0))), []) if room.get("host") == "lab" else _campus.get("desk_loot", [])
	if room.has("loot_sites"):
		_stock_authored_room(room, free, table, rng, already_owns)
		return
	if world == "teach1" and not hw_taken:
		var near_class: Array[String] = free.filter(func(key: String) -> bool:
			var cell := key.split(":")
			return int(cell[1]) > 44 and int(cell[2]) < 14 and String(room.grid[int(cell[2])])[int(cell[1])] == "d")
		_reserve_site(free, near_class, "teach1:47:7", "hw", already_owns, sites)
	if world == "teach1":
		for key: String in free.duplicate():
			if String(room.grid[int(key.get_slice(":", 2))])[int(key.get_slice(":", 1))] == "T":
				pending_loot[key] = "chalk"
				free.erase(key)
	var density := 8 if room.get("host") == "teach" else 3
	var slots := mini(free.size(), ceili(float(sites.size()) / density))
	for _i in slots:
		var site: String = free.pop_at(rng.randi_range(0, free.size() - 1))
		var item := _roll(table, rng.randf())
		if room.get("host") == "teach" and _large_pack_roll(site): item = LARGE_PACK
		if not item.is_empty() and item != "usb": pending_loot[site] = item


func _align_legacy_route_sites(room: Dictionary) -> void:
	for site: Dictionary in room.get("loot_sites", []):
		if not site.has("fixed") or pending_loot.has(site.id): continue
		var previous: Variant = pending_loot.find_key(site.fixed)
		if previous is String and previous.begins_with(String(room.id) + ":"):
			pending_loot.erase(previous)
			pending_loot[site.id] = site.fixed


func _stock_authored_room(room: Dictionary, free: Array[String], table: Array, rng: RandomNumberGenerator, already_owns: Callable) -> void:
	var existing_supply := 0
	for site: Dictionary in room.loot_sites:
		if site.has("fixed"):
			free.erase(site.id)
			if not pending_loot.has(site.id) and not _loot_exists(site.fixed, already_owns):
				pending_loot[site.id] = site.fixed
	for key: String in pending_loot:
		if key.begins_with(String(room.id) + ":") and pending_loot[key] not in ["key", "roomkey", "atlas", "usb"]:
			existing_supply += 1
	var first_floor := int(room.floor) == 1
	var common := "battery" if room.host == "lab" else "coin"
	for i in mini(free.size(), maxi(0, rng.randi_range(1, 2) - existing_supply)):
		var key: String = free.pop_at(rng.randi_range(0, free.size() - 1))
		var item := common
		if not first_floor or i > 0 or existing_supply > 0:
			var rare := rng.randf()
			item = _roll(table, rng.randf())
			if rare < .025: item = "medkit"
			elif room.get("flags", {}).get("principal", false) and rare < .085: item = "elixir"
			elif item.is_empty() or item == "usb": item = common
		pending_loot[key] = item


func _large_pack_roll(site: String) -> bool:
	return hash([str(_rng.seed), site, LARGE_PACK]) % 1000 < LARGE_PACK_CHANCE


func _loot_exists(item: String, already_owns: Callable) -> bool:
	if pending_loot.values().has(item): return true
	if already_owns.is_valid(): return already_owns.call(item)
	return has(item) or ground.any(func(entry: Dictionary) -> bool:
		return entry.id == item or entry.get("contents", {}).get("bag", []).has(item))


func _reserve_site(free: Array[String], group: Array[String], preferred: String, item: String, already_owns: Callable, sites: Dictionary) -> void:
	if _loot_exists(item, already_owns): return
	# A legacy run may have searched every desk here without finding the key.
	var site := preferred if sites.has(preferred) and not pending_loot.has(preferred) else ""
	if site.is_empty():
		for key: String in group:
			if free.has(key):
				site = key
				break
	if not site.is_empty():
		desk_used.erase(site)
		pending_loot[site] = item
		free.erase(site)


func pickup_entries(world: String, space: CampusSpace = null) -> Array:
	var entries := CooperativeGround.local_entries(ground, world, space)
	var room: Dictionary = _rooms.get(world, {})
	var fixtures := {}
	for site: Dictionary in room.get("loot_sites", []): fixtures[site.id] = site
	var sites := _sites_for(world)
	for key: String in sites:
		var item: Variant = pending_loot.get(key)
		if not item is String or (not _items().has(item) and not is_pack(item)): continue
		var fixture: Dictionary = fixtures.get(key, {})
		var covered := fixture.has("handle") and not open_loot_sites.has(key)
		if covered and fixture.type != "glass": continue
		var at: Vector3 = sites[key]
		entries.append({"site": key, "id": item, "world": world, "x": at.x, "y": at.y, "z": at.z})
		if covered: entries.back()["covered"] = true
	if room.has("loot_sites"):
		for key: String in pending_loot:
			if not key.begins_with(world + ":") or sites.has(key): continue
			var item: Variant = pending_loot[key]
			if not item is String or not _items().has(item): continue
			if not _legacy_pickup_sites.has(key):
				_legacy_pickup_sites[key] = CampusLoot.legacy_position(room, key)
			var at: Vector3 = _legacy_pickup_sites[key]
			if at.is_finite():
				entries.append({"site": key, "id": item, "world": world, "x": at.x, "y": at.y, "z": at.z})
	return entries


## Consume the particular site's item only once it fits in the bag.
func pick_up_loot(entry: Dictionary) -> String:
	var site := String(entry.get("site", ""))
	var item := String(entry.get("id", ""))
	if not pending_loot.has(site) or pending_loot[site] != item: return ""
	var room: Dictionary = _rooms.get(site.get_slice(":", 0), {})
	for fixture: Dictionary in room.get("loot_sites", []):
		if fixture.id == site and fixture.has("handle") and not open_loot_sites.has(site): return ""
	if has(item) and not allows_copies(item):
		_say("我：已经带着「%s」了，先留在这里。" % item_name(item))
		return ""
	if is_pack(item):
		if not put_on_pack(entry): return ""
	elif not add(item):
		return ""
	pending_loot.erase(site)
	desk_used[site] = true
	if item == "hw": hw_taken = true
	return item


func _roll(table: Array, roll: float) -> String:
	if table.is_empty(): return ""
	# Tables contain cumulative item thresholds, with the remaining tail reserved for an empty drawer.
	var item_chance := float(table.back()[0])
	var empty_factor := _factor(-0.15)
	if empty_factor < 1.0 and item_chance > 0.0:
		var adjusted_item_chance := 1.0 - (1.0 - item_chance) * empty_factor
		roll *= item_chance / adjusted_item_chance
	for entry: Array in table:
		if roll < float(entry[0]):
			return String(entry[1])
	return ""
