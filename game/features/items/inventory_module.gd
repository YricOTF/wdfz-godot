class_name InventoryModule
extends FeatureModule
## Bag, hot slots, container search and item use, ported from the Web version (reference
## wd-fz.github.io@0bf508a): domain/inventory.js (InventoryRules), items.js (ITEMS, ITEM_USE,
## ITEM_READ, toggleTorch, pill / snack timers) and interact.js (searchContainer, doSearch,
## searchLoot, DESK_LOOT, LAB_LOOT, podium chalk).
##
## Item uses that need unported systems (phone, leave slip, compass, coin, atlas, map, memo,
## umbrella shield, portal materials) answer honestly that they are not ported yet.

signal item_removed(id: String, unit: int)

const STATE_VERSION := 1
const REPEATABLE := ["pill", "snack", "coin", "leave", "medkit", "elixir", "seal", "battery"]
const LEGACY_STACK_SIZE := 99
const DEFAULT_CAPACITY := BagPacking.CAPACITY
const LEGACY_CAPACITY := 8
const SEARCH_SECONDS := 0.8
const SEARCH_REACH := 5.0
const ITEM_READ := ["card", "notebook", "hw", "usb", "key", "roomkey", "metronome", "goggles", "coat", "battery", "chalk", "pen"]
const NOT_PORTED: Array = []
## Dropped items lie where they were put down (user change 2026-11-11; the Web version let them vanish).
const GROUND_MAX := 64
## Pick-up reach in metres (horizontal) and the most a floor may differ (stairs, platforms).
const PICK_REACH := 1.4
const PICK_RISE := 1.1
## Largest angle (radians) between the view and an item that still counts as looking at it.
const PICK_AIM := 0.62
const EMPTY_LINES := ["我：空的。只有一层灰。", "我：空的。抽屉底下用圆珠笔写着一个名字，被涂黑了。", "我：空的。最里面有一小撮头发。"]

var _rooms: Dictionary = {}
var _campus: Dictionary = {}
var _talents: TalentModule
var _kid: WudaKidModule
var bag: Array = []
## The bag lists item types in display order. A missing quantity means one item.
var counts: Dictionary = {}
var _placements: Dictionary = {}
var hot: Array = [null, null]
var torch_on := false
var brolly_up := false          # USE.brollyShield: persisted with the bag, new runs start closed.
var pill_t := 0.0
var snack_t := 0.0
var desk_used: Dictionary = {}
var pending_loot: Dictionary = {}
var key_miss := 0
var hw_taken := false
## [{id, world, x, y, z}] in scene coordinates (metres); only rooms the app allows (not moving or rebuilt spaces).
var ground: Array = []
var _job: Dictionary = {}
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
	torch_on = false
	brolly_up = false
	pill_t = 0.0
	snack_t = 0.0
	desk_used = {}
	pending_loot = {}
	key_miss = 0
	hw_taken = false
	ground = []
	_job = {}
	_rng.randomize()
	_notices = PackedStringArray()


func set_seed(value: int) -> void:
	_rng.seed = value


func capture() -> Dictionary:
	return {"bag": bag.duplicate(), "counts": counts.duplicate(), "hot": hot.duplicate(), "positions": placements().duplicate(true), "separate": true, "torch": torch_on, "brolly": brolly_up, "pill_t": pill_t, "snack_t": snack_t,
		"desk_used": desk_used.duplicate(), "pending_loot": pending_loot.duplicate(), "key_miss": key_miss,
		"hw_taken": hw_taken, "ground": ground.duplicate(true), "rng_seed": str(_rng.seed), "rng_state": str(_rng.state)}


func validate(data: Dictionary) -> String:
	var items: Dictionary = _items()
	# The candidate's actual limit is checked after all module payloads have been validated.
	var limit := capacity_for(_kid != null) if data.has("positions") else _legacy_capacity(_kid != null)
	var separate: Variant = data.get("separate", false)
	if not separate is bool or (data.has("separate") and (not separate or not data.has("positions"))):
		return "背包摆放版本无效"
	var kinds_limit := items.size() + BagPacking.LEGACY_STACKS if separate else limit + (BagPacking.LEGACY_STACKS if data.has("positions") else 0)
	var units_limit := BagPacking.MAX_RESERVE_ITEMS + limit if separate else LEGACY_STACK_SIZE * limit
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
		if not _validate_positions(data, limit): return "背包摆放无效"
	elif _stack_keys(b, quantities, LEGACY_STACK_SIZE).size() > limit:
		return "背包格数超出容量"
	var h: Variant = data.get("hot")
	if not h is Array or h.size() != 2:
		return "快捷栏无效"
	for id: Variant in h:
		if id != null and not (id is String and (b as Array).has(id)):
			return "快捷栏引用了背包外的物品"
	if not SaveSchema.number_in(data.get("pill_t"), 0, 1000) or not SaveSchema.number_in(data.get("snack_t"), 0, 1000):
		return "物品计时无效"
	if not data.get("desk_used") is Dictionary or not data.get("pending_loot") is Dictionary:
		return "翻找记录无效"
	if not String(data.get("rng_state", "")).is_valid_int():
		return "物品随机状态无效"
	return _validate_ground(data.get("ground", []), items)


func validate_snapshot(modules: Dictionary) -> String:
	if not modules.has("items.bag"): return ""
	var data: Dictionary = modules["items.bag"]["data"]
	var holder := bool(modules.get("story.wuda_kid", {}).get("data", {}).get("on", false))
	var keys := _stack_keys(data["bag"], data.get("counts", {}), LEGACY_STACK_SIZE)
	if data.has("positions"):
		if not _validate_positions(data, capacity_for(holder)): return "背包摆放无效"
	elif keys.size() > _legacy_capacity(holder):
		return "背包格数超出容量"
	return ""


static func _validate_positions(data: Dictionary, capacity: int) -> bool:
	var separate: bool = data.get("separate", false)
	var keys := _stack_keys(data["bag"], data.get("counts", {}), 1 if separate else LEGACY_STACK_SIZE)
	return BagPacking.validate(data["positions"], keys, capacity, BagPacking.MAX_RESERVE_ITEMS if separate else BagPacking.LEGACY_STACKS)


## Older saves have no ground list; a present one must name known items in finite places.
static func _validate_ground(list: Variant, items: Dictionary, max_size: int = GROUND_MAX) -> String:
	if not list is Array or (list as Array).size() > max_size:
		return "地上的物品无效"
	for entry: Variant in list:
		if not entry is Dictionary or not items.has(entry.get("id")) or not entry.get("world") is String or String(entry["world"]).is_empty():
			return "地上的物品无效"
		if entry.has("quantity") and (not allows_copies(entry["id"]) or not SaveSchema.is_integer(entry["quantity"], 2, LEGACY_STACK_SIZE)):
			return "地面物品数量无效"
		for axis: String in ["x", "y", "z"]:
			if not SaveSchema.number_in(entry.get(axis), -100000, 100000):
				return "地上的物品位置无效"
	return ""


func restore(data: Dictionary) -> void:
	bag = []
	counts = data.get("counts", {}).duplicate()
	for id: String in data["bag"]:
		if allows_copies(id) and has(id): counts[id] = count(id) + 1
		else: bag.append(id)
	# Old saves are packed on first use, after the side-pocket module is restored.
	_placements = data.get("positions", {}).duplicate(true)
	if not data.get("separate", false):
		# Keep one unit at each former stack's position and find space for the rest.
		for id: String in counts:
			var old_count := ceili(float(count(id)) / LEGACY_STACK_SIZE)
			for index in range(1, old_count):
				var old_key := BagPacking.stack_key(id, index)
				if _placements.has(old_key):
					var position: Array = _placements[old_key]
					_placements.erase(old_key)
					_placements[BagPacking.stack_key(id, index * LEGACY_STACK_SIZE)] = position
	hot = data["hot"].duplicate()
	torch_on = bool(data.get("torch", false)) and bag.has("torch")
	brolly_up = bool(data.get("brolly", false)) and bag.has("brolly")
	pill_t = float(data["pill_t"])
	snack_t = float(data["snack_t"])
	desk_used = data["desk_used"].duplicate()
	pending_loot = data["pending_loot"].duplicate()
	key_miss = int(data.get("key_miss", 0))
	hw_taken = bool(data.get("hw_taken", false))
	ground = []
	for entry: Dictionary in data.get("ground", []):
		ground.append({"id": String(entry["id"]), "world": String(entry["world"]), "x": float(entry["x"]), "y": float(entry["y"]), "z": float(entry["z"])})
		if entry.has("quantity"): ground.back()["quantity"] = int(entry["quantity"])
	_rng.seed = int(String(data.get("rng_seed", "0")))
	_rng.state = int(String(data["rng_state"]))
	_job = {}


func take_notices() -> PackedStringArray:
	var out := _notices
	_notices = PackedStringArray()
	return out


func _say(text: String) -> void:
	_notices.append(text)


func _items() -> Dictionary:
	return _campus.get("items", {})


func capacity() -> int:
	return capacity_for(_kid != null and _kid.on)


func capacity_for(extra_slot: bool) -> int:
	return DEFAULT_CAPACITY + int(extra_slot)


func _legacy_capacity(extra_slot: bool) -> int:
	return int(_campus.get("bag_capacity", LEGACY_CAPACITY)) + int(extra_slot)


func _factor(delta: float) -> float:
	return _kid.factor(delta) if _kid != null else 1.0


func item_name(id: String) -> String:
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
		_placements = BagPacking.pack(keys, capacity(), _placements)
	return _placements


func move_stack(key: String, cell: int, rotated: bool) -> bool:
	var positions := placements()
	if not positions.has(key) or not BagPacking.can_place(positions, key, cell, rotated, capacity()):
		return false
	positions[key] = [cell, rotated]
	return true


func sort_grid() -> void:
	var keys := _stack_keys(bag, counts)
	var sorted := BagPacking.pack(keys, capacity())
	# Keep a complete existing arrangement if the automatic pass would need extra reserve.
	if _reserve_cells(sorted) <= _reserve_cells(placements()) and BagPacking.validate(sorted, keys, capacity(), BagPacking.MAX_RESERVE_ITEMS):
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
	for key: String in placements():
		var size := BagPacking.footprint(BagPacking.item_id(key))
		total += size.x * size.y
	return total


func carried_weight() -> int:
	var total := 0
	var seen := {}
	for id: String in bag:
		if seen.has(id): continue
		total += BagPacking.weight(id) * count(id)
		seen[id] = true
	return total


func _weight_fraction() -> float:
	return clampf(inverse_lerp(BagPacking.HEAVY_WEIGHT, BagPacking.FULL_PENALTY_WEIGHT, carried_weight()), 0.0, 1.0)


func weight_speed() -> float:
	return lerpf(1.0, 0.8, _weight_fraction())


func weight_recovery() -> float:
	return lerpf(1.0, 0.7, _weight_fraction())


func _space_for(id: String) -> Array:
	return BagPacking.find_space(placements(), BagPacking.stack_key(id, count(id)), capacity())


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
	var space := _space_for("phone")
	if space.is_empty():
		var positions := placements()
		var limit := capacity()
		for index in range(bag.size() - 1, -1, -1):
			var id := String(bag[index])
			for unit in count(id):
				var cell := int(positions[BagPacking.stack_key(id, unit)][0])
				if cell >= limit: continue
				if remove(id, unit):
					displaced = {"id": id, "unit": unit}
					space = [cell, false]
					break
			if not space.is_empty(): break
	if not space.is_empty():
		bag.append("phone")
		_placements[BagPacking.stack_key("phone", 0)] = space
	return displaced


func add(id: String) -> bool:
	if not _items().has(id) or (has(id) and not allows_copies(id)):
		return false
	var space := _space_for(id)
	if space.is_empty():
		var size := BagPacking.footprint(id)
		_say("我：装不下了。" if size == Vector2i.ONE else "我：装不下了。需要 %d×%d 的空位。" % [size.x, size.y])
		return false
	var quantity := count(id)
	_placements[BagPacking.stack_key(id, quantity)] = space
	if quantity > 0: counts[id] = quantity + 1
	else: bag.append(id)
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
		return true
	bag.remove_at(i)
	item_removed.emit(id, unit)
	if has(id): return true
	for k in 2:
		if hot[k] == id:
			hot[k] = null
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


## Leave a dropped item at a scene position. The oldest one is lost when the ground list is full.
func place_on_ground(id: String, world: String, at: Vector3, quantity: int = 1) -> void:
	if not _items().has(id) or world.is_empty():
		return
	ground.append({"id": id, "world": world, "x": at.x, "y": at.y, "z": at.z})
	if quantity > 1: ground.back()["quantity"] = quantity
	while ground.size() > GROUND_MAX:
		ground.remove_at(0)


func ground_in(world: String) -> Array:
	var out: Array = []
	for entry: Dictionary in ground:
		if String(entry["world"]) == world:
			out.append(entry)
	return out


## The ground item to pick up: within reach of the feet, at about the same floor, and close to where the
## camera looks (the crosshair), so with several on the floor the one looked at is taken. -1 when none.
func ground_target(world: String, feet: Vector3, eye: Vector3, look: Vector3, visible: Callable = Callable()) -> int:
	var best := -1
	var best_angle := PICK_AIM
	var dir := look.normalized()
	for i in ground.size():
		var entry: Dictionary = ground[i]
		if String(entry["world"]) != world or absf(float(entry["y"]) - feet.y) > PICK_RISE:
			continue
		var spot := Vector3(float(entry["x"]), float(entry["y"]), float(entry["z"]))
		if Vector2(spot.x - feet.x, spot.z - feet.z).length() > PICK_REACH:
			continue
		var angle := dir.angle_to(spot - eye)
		if angle < best_angle and (not visible.is_valid() or visible.call(eye, spot)):
			best_angle = angle
			best = i
	return best


func ground_name(index: int) -> String:
	return item_name(String(ground[index]["id"])) if index >= 0 and index < ground.size() else ""


## Pick a ground item up through the ordinary bag rules: a full bag or a second copy leaves it where it lies.
func pick_up(index: int) -> String:
	if index < 0 or index >= ground.size():
		return ""
	var id := String(ground[index]["id"])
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


func set_hot(index: int, id: Variant) -> bool:
	if index < 0 or index > 1 or (id != null and not has(String(id))):
		return false
	hot[index] = id
	return true


func hot_names() -> Array[String]:
	var names: Array[String] = []
	for id: Variant in hot:
		if id == null:
			names.append("空")
		else:
			var quantity := count(id)
			names.append(item_name(id) + (" ×%d" % quantity if quantity > 1 else ""))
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
		return {"toast": "快捷栏 %d 是空的 —— 打开背包，选中物品后点「放到快捷栏 %d」" % [index + 1, index + 1]}
	if not has(String(id)):
		hot[index] = null
		return {"toast": "「%s」已经不在了" % item_name(String(id))}
	return use(String(id), tsec)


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


# ---- searching (interact.js searchContainer / searchTick / doSearch) ----

func searching() -> bool:
	return not _job.is_empty()


func search_seconds() -> float:
	return SEARCH_SECONDS * _factor(-0.20)


func search_progress() -> float:
	return 0.0 if _job.is_empty() else clampf(float(_job["t"]) / search_seconds(), 0.0, 1.0)


func start_search(room_id: String, c: int, r: int, me: Vector2) -> bool:
	var key := "%s:%d:%d" % [room_id, c, r]
	if desk_used.has(key):
		_say("我：翻过了。")
		return false
	if not _job.is_empty(): return false
	_job = {"room": room_id, "c": c, "r": r, "x": me.x, "y": me.y, "t": 0.0}
	return true


## Walking away (5 units) or leaving the room cancels a search.
func search_tick(dt: float, room_id: String, me: Vector2) -> void:
	if _job.is_empty():
		return
	if room_id != _job["room"] or me.distance_to(Vector2(_job["x"], _job["y"])) > SEARCH_REACH:
		_job = {}
		_say("我：手一松，没翻完。")
		return
	_job["t"] = float(_job["t"]) + dt
	if float(_job["t"]) >= search_seconds():
		var j := _job
		_job = {}
		do_search(String(j["room"]), int(j["c"]), int(j["r"]))


func cancel_search() -> void:
	_job = {}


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


func _loot(key: String, id: String) -> void:
	if add(id):
		desk_used[key] = true
		pending_loot.erase(key)
	else:
		pending_loot[key] = id
		desk_used.erase(key)
		if has(id) and not allows_copies(id):
			_say("我：这里有「%s」。我已经带着一份，先把它留在这里。" % item_name(id))


func do_search(room_id: String, c: int, r: int) -> void:
	var key := "%s:%d:%d" % [room_id, c, r]
	if desk_used.has(key):
		return
	if pending_loot.has(key):
		_loot(key, String(pending_loot[key]))
		return
	if BagPacking.find_space(placements(), BagPacking.stack_key("coin", -1), capacity()).is_empty() and not bag.any(can_add):
		_say("我：装不下了。先腾出一个空位再翻。")
		return
	desk_used[key] = true
	var room: Dictionary = _rooms.get(room_id, {})
	var principal := bool(room.get("flags", {}).get("principal", false))
	if room.get("host") == "admin":
		var miss: Array = []
		for k: String in ["key", "roomkey"]:
			if not has(k):
				miss.append(k)
		var pity := principal and key_miss >= 3
		if not miss.is_empty() and (pity or _rng.randf() < (0.45 if principal else 0.01)):
			key_miss = 0
			var kk := String(miss[int(floor(_rng.randf() * miss.size()))])
			_say("我：抽屉最里面压着一串车钥匙，牌号刻在环上。" if kk == "key" else "我：抽屉里有一把铜钥匙，塑料标签上写着「机房」。")
			_loot(key, kk)
			return
		if not miss.is_empty() and principal:
			key_miss += 1
		if principal:
			var pr := _rng.randf()
			if pr < 0.12 and not has("atlas"):
				_say("我：抽屉里卷着一大张图纸，是整个学校每一层的平面图。")
				_loot(key, "atlas")
				return
			if pr < 0.18:
				_say("我：一个空药盒里只剩一粒药丸，盒子上的字被刮掉了。")
				_loot(key, "elixir")
				return
	var grid: Array = room.get("grid", [])
	if room_id == "lab3" and r < grid.size() and String(grid[r]).substr(c, 1) == "R" and not has("usb"):
		_say("我：货架最上层有个文件盒，里面躺着一个 U 盘。标签上写着「门禁」。")
		_loot(key, "usb")
		return
	if room.get("host") == "lab":
		var table: Variant = _campus.get("lab_loot", {}).get(str(int(room.get("floor", 0))))
		var lv := _roll(table, _rng.randf()) if table is Array else ""
		if lv.is_empty():
			_say("我：空的。抽屉里只有一层灰。")
		else:
			_loot(key, lv)
		return
	var give := _roll(_campus.get("desk_loot", []), _rng.randf())
	if room_id == "teach1" and not hw_taken and r > 1 and r < 14:
		hw_taken = true
		give = "hw"
	if not give.is_empty():
		_loot(key, give)
	else:
		_say(EMPTY_LINES[_rng.randi() % EMPTY_LINES.size()])


## interact.js 'T': the own classroom's podium holds the handover note (InvestigationModule.notice, handled by the app);
## other podiums in teach1 have a piece of chalk.
func podium(room_id: String, c: int, r: int) -> Dictionary:
	if CampusGeometry.is_handover_podium(_campus, room_id, [c, r]):
		return {"notice": ""}
	if room_id == "teach1":
		if has("chalk"):
			return {"notice": "我：讲台上有一支粉笔，我已经带了一支。"}
		if add("chalk"):
			_notices.remove_at(_notices.size() - 1)
			return {"notice": "我：讲台上有一支粉笔。"}
		return {}
	return {"notice": "我：讲台是空的。"}
