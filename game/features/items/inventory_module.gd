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
const SEARCH_SECONDS := .8
const SEARCH_REACH := 5.0 # legacy world units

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
const EQUIPMENT_LIMITS := {"torch": 100.0, "power_bank": 200.0}
var charge: Dictionary = {}
var coat_on := false
var torch_on := false
var brolly_up := false          # USE.brollyShield: persisted with the bag, new runs start closed.
var pill_t := 0.0
var snack_t := 0.0
var desk_used: Dictionary = {}
## Unclaimed items by stable site. Earlier saves identify their drawers by tile.
var pending_loot: Dictionary = {}
var stocked_rooms: Dictionary = {}
var open_loot_sites: Dictionary = {}
const IDENTITY_ITEMS := ["id_sam", "id_jensen"]
const SHELF_TRIES := 3
var identity_search := {}
var identity_new: Array[String] = []
var key_miss := 0
var hw_taken := false
## [{id, world, x, y, z}] in scene coordinates (metres); only rooms the app allows (not moving or rebuilt spaces).
var ground: Array = []
var _loot_sites: Dictionary = {}
var _student_drawer_targets: Dictionary = {}
var _legacy_pickup_sites: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _notices: PackedStringArray = []
var _job: Dictionary = {}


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
	charge.clear()
	coat_on = false
	brolly_up = false
	pill_t = 0.0
	snack_t = 0.0
	desk_used = {}
	pending_loot = {}
	stocked_rooms = {}
	open_loot_sites = {}
	_legacy_pickup_sites = {}
	identity_search = {}
	identity_new.clear()
	_job.clear()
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
		"equipment_charge": charge.duplicate(), "coat_on": coat_on,
		"desk_used": desk_used.duplicate(), "pending_loot": pending_loot.duplicate(), "identity_search": identity_search.duplicate(true), "key_miss": key_miss,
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
	if not valid_charge(data.get("equipment_charge", {}), b): return "物品电量无效"
	if not data.get("coat_on", false) is bool or (data.get("coat_on", false) and not b.has("coat")): return "外套状态无效"
	var h: Variant = data.get("hot")
	if not h is Array or h.size() != 2:
		return "快捷栏无效"
	for id: Variant in h:
		if id != null and not (id is String and b.has(id)):
			return "快捷栏引用了背包外的物品"
	if not SaveSchema.number_in(data.get("pill_t"), 0, 1000) or not SaveSchema.number_in(data.get("snack_t"), 0, 1000):
		return "物品计时无效"
	if not valid_loot_records(data, _items()):
		return "翻找记录无效"
	if not valid_stocked_rooms(data.get("stocked_rooms", {}), _rooms):
		return "物资地点记录无效"
	if not CampusLoot.valid_open_sites(data.get("open_loot_sites", {}), _rooms):
		return "容器状态无效"
	if not valid_identity_search(data.get("identity_search", {})): return "身份卡搜查记录无效"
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
				if not valid_charge(contents.get("equipment_charge", {}), contents["bag"]): return "书包内物品电量无效"
			if entry.has("phone_device"):
				var device: Variant = entry["phone_device"]
				if not device is Dictionary or contents.is_empty() or not contents["bag"].has("phone") or not SaveSchema.number_in(device.get("battery"), 0, 100):
					return "书包内手机状态无效"
		elif not items.has(entry["id"]) or entry.has("contents") or entry.has("units"):
			return "地上的物品无效"
		if entry.has("charge") and (not EQUIPMENT_LIMITS.has(entry["id"]) or not SaveSchema.number_in(entry["charge"], 0, float(EQUIPMENT_LIMITS[entry["id"]]))):
			return "地面物品电量无效"
		if entry.has("quantity") and (not allows_copies(entry["id"]) or not SaveSchema.is_integer(entry["quantity"], 2, LEGACY_STACK_SIZE)):
			return "地面物品数量无效"
		for axis: String in ["x", "y", "z"]:
			if not SaveSchema.number_in(entry.get(axis), -100000, 100000):
				return "地上的物品位置无效"
		if entry.has("yaw") and not SaveSchema.number_in(entry["yaw"], -TAU, TAU): return "地面摆放方向无效"
	return ""


## Old saves use tile coordinates, newer saves also use named furniture.
## Do not bind legacy keys to today's layout. Reject corrupt value types
## before they can reach the typed search and migration loops.
static func valid_loot_records(data: Dictionary, items: Dictionary) -> bool:
	var used: Variant = data.get("desk_used")
	var pending: Variant = data.get("pending_loot")
	if not used is Dictionary or not pending is Dictionary: return false
	for key: Variant in used:
		if not key is String or key.is_empty() or not used[key] is bool or not used[key]: return false
	for key: Variant in pending:
		if not key is String or key.is_empty(): return false
		var id: Variant = pending[key]
		if not id is String or not (items.has(id) or is_pack(id)): return false
	return true


static func valid_stocked_rooms(value: Variant, rooms: Dictionary) -> bool:
	if not value is Dictionary or value.size() > rooms.size(): return false
	for id: Variant in value:
		if not id is String or not rooms.has(id) or not value[id] is bool or not value[id]: return false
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
	_restore_charge(data)
	coat_on = bool(data.get("coat_on", false)) and has("coat")
	torch_on = bool(data.get("torch", false)) and has("torch") and battery("torch") > 0.0
	brolly_up = bool(data.get("brolly", false)) and bag.has("brolly")
	pill_t = float(data["pill_t"])
	snack_t = float(data["snack_t"])
	desk_used = data["desk_used"].duplicate()
	pending_loot = data["pending_loot"].duplicate()
	stocked_rooms = data.get("stocked_rooms", {}).duplicate()
	open_loot_sites = data.get("open_loot_sites", {}).duplicate()
	_legacy_pickup_sites = {}
	identity_search = data.get("identity_search", {}).duplicate(true)
	_job.clear()
	restore_legacy_desk_finds(data, _rooms, desk_used)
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
	contents["equipment_charge"] = {}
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
		if amount > 0 and charge.has(id): contents["equipment_charge"][id] = battery(id)
	return contents


func _load_contents(contents: Dictionary) -> void:
	bag = contents["bag"]
	counts = contents["counts"]
	_placements = contents["positions"]
	_restore_charge(contents)
	coat_on = coat_on and has("coat")


## Returns the original unit keys retained in the two hands for the host's
## ownership ledger. Everything else stays inside the physical bag.
func take_off_pack(world: String, at: Vector3, commit: bool = true) -> Dictionary:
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
	if not commit: return {"entry": entry, "kept": kept}
	var carried := _contents(kept)
	for unit in range(count("medkit") - 1, -1, -1):
		if stored.has(BagPacking.stack_key("medkit", unit)): item_removed.emit("medkit", unit)
	start_hands()
	_load_contents(carried)
	_sync_hands()
	torch_on = torch_on and has("torch")
	brolly_up = brolly_up and has("brolly")
	return {"entry": entry, "kept": kept}


func put_on_pack(entry: Dictionary, commit: bool = true) -> bool:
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
	var combined_charge: Dictionary = contents.get("equipment_charge", {}).duplicate()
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
		if charge.has(id): combined_charge[id] = charge[id]
	if not commit: return true
	# A treatment selected in hand can change index when it joins the contents.
	for unit in count("medkit"): item_removed.emit("medkit", unit)
	worn_pack = kind
	pack_uid = String(entry.get("uid", ""))
	contents["equipment_charge"] = combined_charge
	_load_contents(contents)
	_sync_hands()
	_say("我：背上了%s。" % item_name(kind))
	return true


func pack_target_error(entry: Dictionary, id: String, unit: int) -> String:
	if worn_pack.is_empty() or not is_pack(String(entry.get("id", ""))): return "请先穿戴来源书包。"
	if not pack_uid.is_empty() and entry.get("uid") == pack_uid: return "请选择另一只书包。"
	if worn_pack == LARGE_PACK and entry["id"] == STANDARD_PACK: return "大书包不能向普通书包快捷转移。"
	if is_bound(id) or not has(id) or unit < 0 or unit >= count(id): return "这件物品无法转移。"
	var cell := int(placements().get(BagPacking.stack_key(id, unit), [-1])[0])
	if BagPacking.hand_slot(cell, capacity()) >= 0: return "先把手里的物品收进书包。"
	return ""


func transfer_into_pack(entry: Dictionary, id: String, unit: int) -> String:
	var why := pack_target_error(entry, id, unit)
	if not why.is_empty(): return why
	var destination := InventoryModule.new(_rooms, _campus, null, _kid)
	destination.start_hands()
	if not destination.put_on_pack(entry) or not destination.add(id):
		return "目标书包没有足够的可用空间，或已有同类物品。"
	if charge.has(id): destination.charge[id] = charge[id]
	if not remove(id, unit): return "物品已经变动。"
	entry["contents"] = destination._contents(destination.placements())
	return ""


func _legacy_capacity(extra_slot: bool) -> int:
	return int(_campus.get("bag_capacity", LEGACY_CAPACITY)) + int(extra_slot)


func _factor(delta: float) -> float:
	return _kid.factor(delta) if _kid != null else 1.0


static func valid_charge(data: Variant, ids: Array) -> bool:
	if not data is Dictionary: return false
	for id: String in data:
		if not ids.has(id) or not EQUIPMENT_LIMITS.has(id) or not SaveSchema.number_in(data[id], 0, float(EQUIPMENT_LIMITS[id])):
			return false
	return true


func _restore_charge(data: Dictionary) -> void:
	charge.clear()
	for id: String in EQUIPMENT_LIMITS:
		if has(id): charge[id] = float(data.get("equipment_charge", {}).get(id, EQUIPMENT_LIMITS[id]))


func _initial_charge(id: String) -> float:
	if id != "torch" or (_kid != null and _kid.on): return float(EQUIPMENT_LIMITS[id])
	var bucket := _rng.randi_range(1, 100)
	if bucket <= 30: return float(_rng.randi_range(33, 70))
	if bucket <= 80: return float(_rng.randi_range(71, 85))
	return float(_rng.randi_range(86, 97))


func battery(id: String) -> float:
	return float(charge.get(id, EQUIPMENT_LIMITS.get(id, -1.0))) if has(id) else -1.0


func drain_torch(game_minutes: float) -> void:
	if not torch_on or not has("torch"): return
	charge["torch"] = maxf(0.0, battery("torch") - maxf(0.0, game_minutes) * 100.0 / 2880.0)
	if battery("torch") == 0.0:
		torch_on = false
		_say("手电没电了。")


func recharge_torch(amount: float) -> void:
	if has("torch"): charge["torch"] = minf(100.0, battery("torch") + amount)


func charge_from_bank(phone: PhoneModule) -> String:
	var supplied := phone.receive_charge(maxf(0.0, battery("power_bank")))
	if supplied <= 0.0: return "请检查手机、充电宝电量和剩余充电空间。"
	charge["power_bank"] = battery("power_bank") - supplied
	return "手机充入 %.1f 点，充电宝剩余 %.1f 点。" % [supplied, battery("power_bank")]


func charge_from_phone(phone: PhoneModule) -> String:
	var gain := minf(5.0, 100.0 - battery("torch"))
	if not has("torch") or gain <= 0.0: return "需要一把未充满的手电筒。"
	if not phone.spend_charge(gain / 5.0): return "手机电量不足或已关机。"
	recharge_torch(gain)
	return "手电电量 %.1f%%。" % battery("torch")


func use_battery(unit: int) -> bool:
	if not has("torch") or battery("torch") >= 100.0 or not remove("battery", unit): return false
	recharge_torch(10.0)
	return true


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


func add(id: String, saved_charge: float = -1.0) -> bool:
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
	if EQUIPMENT_LIMITS.has(id):
		charge[id] = saved_charge if saved_charge >= 0.0 else _initial_charge(id)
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
	elif id == "coat":
		coat_on = false
	if id == "brolly":
		brolly_up = false
	charge.erase(id)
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
func place_on_ground(id: String, world: String, at: Vector3, quantity: int = 1, saved_charge: float = -1.0) -> void:
	if not _items().has(id) or world.is_empty():
		return
	ground.append({"id": id, "world": world, "x": at.x, "y": at.y, "z": at.z})
	if saved_charge >= 0.0 and EQUIPMENT_LIMITS.has(id): ground.back()["charge"] = saved_charge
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
	if not add(id, float(ground[index].get("charge", -1.0))):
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
			if battery("torch") <= 0.0: return {"toast": "手电没电了。"}
			torch_on = not torch_on
			return {"toast": "手电：开" if torch_on else "手电：关"}
		"coat":
			coat_on = not coat_on
			return {"toast": "已穿上厚外套" if coat_on else "已脱下厚外套"}
		"power_bank":
			return {"charge_phone": true}
		"battery":
			return {"use_torch_cell": unit}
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
		_reserve_site(free, near_class, "teach1:48:10", "hw", already_owns, sites)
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


static func restore_legacy_desk_finds(data: Dictionary, rooms: Dictionary, searched: Dictionary) -> void:
	if data.has("stocked_rooms"): return
	for key: String in data.get("pending_loot", {}):
		var cell := key.split(":")
		if cell.size() != 3 or not cell[1].is_valid_int() or not cell[2].is_valid_int(): continue
		if CampusLoot.is_student_desk(rooms.get(cell[0], {}), int(cell[1]), int(cell[2])):
			searched[key] = true


func _student_site(key: String, room: Dictionary) -> bool:
	var cell := key.split(":")
	return cell.size() == 3 and cell[1].is_valid_int() and cell[2].is_valid_int() \
		and CampusLoot.is_student_desk(room, int(cell[1]), int(cell[2]))


func target_student_drawer(world: String, feet: Vector3, eye: Vector3, look: Vector3, visible: Callable, seat_query: Callable = Callable()) -> Array:
	var room: Dictionary = _rooms.get(world, {})
	if room.get("host") != "teach": return []
	if not _student_drawer_targets.has(world):
		var targets: Array = []
		var sites := _sites_for(world)
		for key: String in sites:
			if not _student_site(key, room): continue
			var point: Vector3 = sites[key]
			var cell := key.split(":")
			targets.append({"site": key, "cell": [int(cell[1]), int(cell[2])], "x": point.x, "y": point.y, "z": point.z})
		_student_drawer_targets[world] = targets
	var targets: Array = _student_drawer_targets[world]
	var index := CooperativeGround.target(targets, feet, eye, look, visible)
	if index < 0: return []
	var cell: Array = targets[index].cell
	if seat_query.is_valid() and not seat_query.call(world, int(cell[0]), int(cell[1])).is_empty(): return []
	return cell


func searching() -> bool:
	return not _job.is_empty()


func search_seconds() -> float:
	return SEARCH_SECONDS * _factor(-.20)


func search_progress() -> float:
	return 0.0 if _job.is_empty() else clampf(float(_job.t) / search_seconds(), 0.0, 1.0)


func start_search(room_id: String, col: int, row: int, at: Vector2) -> bool:
	if searching(): return false
	var room: Dictionary = _rooms.get(room_id, {})
	var shelf := CampusLoot.is_identity_shelf(room, col, row)
	if not shelf and not CampusLoot.is_student_desk(room, col, row): return false
	var key := CampusGeometry.door_key(room, col, row)
	if not shelf and desk_used.has(key):
		_say("我：这个抽屉已经翻过了。")
		return false
	stock_room(room_id)
	_job = {"room": room_id, "key": key, "at": at, "t": 0.0, "shelf": shelf}
	return true


func search_tick(delta: float, room_id: String, at: Vector2) -> void:
	if not searching(): return
	if room_id != _job.room or at.distance_to(_job.at) > SEARCH_REACH:
		cancel_search()
		_say("我：手一松，没翻完。")
		return
	_job.t += delta
	if search_progress() < 1.0: return
	var job := _job
	cancel_search()
	if job.shelf:
		search_identity("shelf")
		return
	desk_used[job.key] = true
	if not pending_loot.has(job.key):
		_say("我：抽屉是空的。")


func cancel_search() -> void:
	_job = {}


func toggle_loot_fixture(site: String) -> void:
	if not open_loot_sites.erase(site): open_loot_sites[site] = true


func pickup_entries(world: String, space: CampusSpace = null) -> Array:
	var entries := CooperativeGround.local_entries(ground, world, space)
	var room: Dictionary = _rooms.get(world, {})
	var fixtures := {}
	for site: Dictionary in room.get("loot_sites", []): fixtures[site.id] = site
	var sites := _sites_for(world)
	for key: String in sites:
		var item: Variant = pending_loot.get(key)
		if not item is String or (not _items().has(item) and not is_pack(item)): continue
		if not desk_used.has(key) and _student_site(key, room): continue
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
	if not desk_used.has(site) and _student_site(site, room): return ""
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


static func valid_identity_search(data: Variant) -> bool:
	if not data is Dictionary: return false
	if data.is_empty(): return true
	if not SaveSchema.is_integer(data.get("shelf"), 0, SHELF_TRIES) or not data.get("gap") is bool or not data.get("usb") is bool:
		return false
	if not data.get("seen") is Dictionary or not data.get("pending") is Dictionary: return false
	for id: Variant in data["seen"]:
		if id not in IDENTITY_ITEMS or data["seen"][id] != true: return false
	for where: Variant in data["pending"]:
		var pending: Variant = data["pending"][where]
		if where not in ["shelf", "gap"] or not pending is Array or pending.size() > 2: return false
		for id: Variant in pending:
			if id not in IDENTITY_ITEMS + ["usb"]: return false
	return true



static func identity_pick(seed_value: int, where: String, attempt: int) -> String:
	var roll := posmod(hash([str(seed_value), where, attempt]), 100)
	return "id_sam" if roll < 5 else ("id_jensen" if roll < 15 else "")


func search_identity(where: String) -> void:
	if identity_search.is_empty():
		identity_search = {"shelf": 0, "gap": false, "usb": false, "seen": {}, "pending": {}}
	var pending: Array = identity_search["pending"].get(where, [])
	# The access USB now has a physical tray. Discard the legacy shelf claim.
	pending.erase("usb")
	if pending.is_empty():
		var attempt := int(identity_search["shelf"]) if where == "shelf" else 0
		if (where == "shelf" and attempt >= SHELF_TRIES) or (where == "gap" and identity_search["gap"]):
			_say("我：这里已经翻过了。")
			return
		if where == "gap":
			identity_search["gap"] = true
		else:
			identity_search["shelf"] = attempt + 1
		var card := identity_pick(_rng.seed, where, attempt)
		if not card.is_empty() and not identity_search["seen"].has(card):
			identity_search["seen"][card] = true
			if not has(card): pending.append(card)
		if pending.is_empty():
			identity_search["pending"].erase(where)
			_say("我：只有灰和纸屑。")
			return
	var left: Array = []
	for id: String in pending:
		if add(id):
			if id in IDENTITY_ITEMS: identity_new.append(id)
		elif not has(id):
			left.append(id)
	if left.is_empty(): identity_search["pending"].erase(where)
	else:
		identity_search["pending"][where] = left
		_say("我：这些东西还在原处。腾出位置再来拿。")


func take_identity_cards() -> Array[String]:
	var items_found := identity_new
	identity_new = []
	return items_found
