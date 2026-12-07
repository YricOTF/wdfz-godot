class_name InventoryModule
extends FeatureModule
## Bag, hot slots, campus loot and item use. Uses the original desk and lab loot tables.
##
## Item uses that need unported systems (phone, leave slip, compass, coin, atlas, map, memo,
## umbrella shield, portal materials) answer honestly that they are not ported yet.

signal item_depleted(id: String)

const STATE_VERSION := 1
const STACKABLE := ["pill", "snack", "coin", "leave", "medkit", "elixir", "seal", "battery"]
const MAX_STACK := 99
const DEFAULT_CAPACITY := 8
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

var _rooms: Dictionary = {}
var _campus: Dictionary = {}
var _talents: TalentModule
var _kid: WudaKidModule
var bag: Array = []
## The bag lists item types in display order. A missing quantity means one item.
var counts: Dictionary = {}
var hot: Array = [null, null]
var torch_on := false
var brolly_up := false          # USE.brollyShield: persisted with the bag, new runs start closed.
var pill_t := 0.0
var snack_t := 0.0
var desk_used: Dictionary = {}
## Unclaimed items by furniture tile. Older saves already use this for loot left in a drawer.
var pending_loot: Dictionary = {}
var stocked_rooms: Dictionary = {}
var key_miss := 0
var hw_taken := false
## [{id, world, x, y, z}] in scene coordinates (metres); only rooms the app allows (not moving or rebuilt spaces).
var ground: Array = []
var _loot_sites: Dictionary = {}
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
	hot = [null, null]
	torch_on = false
	brolly_up = false
	pill_t = 0.0
	snack_t = 0.0
	desk_used = {}
	pending_loot = {}
	stocked_rooms = {}
	key_miss = 0
	hw_taken = false
	ground = []
	_rng.randomize()
	_notices = PackedStringArray()


func set_seed(value: int) -> void:
	_rng.seed = value


func capture() -> Dictionary:
	return {"bag": bag.duplicate(), "counts": counts.duplicate(), "hot": hot.duplicate(), "torch": torch_on, "brolly": brolly_up, "pill_t": pill_t, "snack_t": snack_t,
		"desk_used": desk_used.duplicate(), "pending_loot": pending_loot.duplicate(), "key_miss": key_miss,
		"hw_taken": hw_taken, "stocked_rooms": stocked_rooms.duplicate(), "ground": ground.duplicate(true),
		"rng_seed": str(_rng.seed), "rng_state": str(_rng.state)}


func validate(data: Dictionary) -> String:
	var items: Dictionary = _items()
	# The candidate's actual limit is checked after all module payloads have been validated.
	var limit := capacity_for(_kid != null)
	var b: Variant = data.get("bag")
	if not b is Array or b.size() > limit:
		return "背包无效"
	for id: Variant in b:
		if not id is String or not items.has(id):
			return "背包里有未知物品：%s" % id
	var quantities: Variant = data.get("counts", {})
	if not quantities is Dictionary:
		return "背包数量无效"
	for id: Variant in quantities:
		if not id is String or not stackable(id) or b.count(id) != 1 or not SaveSchema.is_integer(quantities[id], 2, MAX_STACK * limit):
			return "背包数量无效"
	if _slots_used(b, quantities) > limit: return "背包格数超出容量"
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
	if not valid_stocked_rooms(data.get("stocked_rooms", {}), _rooms):
		return "物资地点记录无效"
	if not String(data.get("rng_state", "")).is_valid_int():
		return "物品随机状态无效"
	return _validate_ground(data.get("ground", []), items)


func validate_snapshot(modules: Dictionary) -> String:
	if not modules.has("items.bag"): return ""
	var data: Dictionary = modules["items.bag"]["data"]
	var holder := bool(modules.get("story.wuda_kid", {}).get("data", {}).get("on", false))
	if _slots_used(data["bag"], data.get("counts", {})) > capacity_for(holder):
		return "背包格数超出容量"
	return ""


## Older saves have no ground list; a present one must name known items in finite places.
static func _validate_ground(list: Variant, items: Dictionary, max_size: int = GROUND_MAX) -> String:
	if not list is Array or (list as Array).size() > max_size:
		return "地上的物品无效"
	for entry: Variant in list:
		if not entry is Dictionary or not items.has(entry.get("id")) or not entry.get("world") is String or String(entry["world"]).is_empty():
			return "地上的物品无效"
		if entry.has("quantity") and (not stackable(entry["id"]) or not SaveSchema.is_integer(entry["quantity"], 2, MAX_STACK)):
			return "地面物品数量无效"
		for axis: String in ["x", "y", "z"]:
			if not SaveSchema.number_in(entry.get(axis), -100000, 100000):
				return "地上的物品位置无效"
	return ""


static func valid_stocked_rooms(value: Variant, rooms: Dictionary) -> bool:
	if not value is Dictionary or value.size() > rooms.size(): return false
	for id: Variant in value:
		if not rooms.has(id) or value[id] != true: return false
	return true


func restore(data: Dictionary) -> void:
	bag = []
	counts = data.get("counts", {}).duplicate()
	for id: String in data["bag"]:
		if stackable(id) and has(id): counts[id] = count(id) + 1
		else: bag.append(id)
	hot = data["hot"].duplicate()
	torch_on = bool(data.get("torch", false)) and bag.has("torch")
	brolly_up = bool(data.get("brolly", false)) and bag.has("brolly")
	pill_t = float(data["pill_t"])
	snack_t = float(data["snack_t"])
	desk_used = data["desk_used"].duplicate()
	pending_loot = data["pending_loot"].duplicate()
	stocked_rooms = data.get("stocked_rooms", {}).duplicate()
	key_miss = int(data.get("key_miss", 0))
	hw_taken = bool(data.get("hw_taken", false))
	ground = []
	for entry: Dictionary in data.get("ground", []):
		ground.append({"id": String(entry["id"]), "world": String(entry["world"]), "x": float(entry["x"]), "y": float(entry["y"]), "z": float(entry["z"])})
		if entry.has("quantity"): ground.back()["quantity"] = int(entry["quantity"])
	_rng.seed = int(String(data.get("rng_seed", "0")))
	_rng.state = int(String(data["rng_state"]))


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
	return int(_campus.get("bag_capacity", DEFAULT_CAPACITY)) + int(extra_slot)


func _factor(delta: float) -> float:
	return _kid.factor(delta) if _kid != null else 1.0


func item_name(id: String) -> String:
	return String(_items().get(id, {}).get("n", id))


func item_text(id: String) -> String:
	return String(_items().get(id, {}).get("d", ""))


func has(id: String) -> bool:
	return bag.has(id)


static func stackable(id: String) -> bool:
	return id in STACKABLE


func count(id: String) -> int:
	return int(counts.get(id, 1)) if has(id) else 0


static func _slots_used(ids: Array, quantities: Dictionary) -> int:
	var slots := ids.size()
	for amount: Variant in quantities.values():
		slots += ceili(float(amount) / MAX_STACK) - 1
	return slots


func slot_count() -> int:
	return _slots_used(bag, counts)


func can_add(id: String) -> bool:
	if has(id):
		return stackable(id) and (count(id) % MAX_STACK != 0 or slot_count() < capacity())
	return _items().has(id) and slot_count() < capacity()


func is_bound(id: String) -> bool:
	return id == "phone" and _talents != null and _talents.has("tech")


## An older save could fill the slot after dropping its phone. The caller
## places the displaced item in the world using the restored player position.
func restore_bound_phone() -> String:
	if not is_bound("phone") or has("phone"): return ""
	var displaced := ""
	if slot_count() >= capacity():
		# Empty the smallest last stack, preferring the last item for old single-item bags.
		var smallest := MAX_STACK + 1
		for index in range(bag.size() - 1, -1, -1):
			var partial := (count(bag[index]) - 1) % MAX_STACK + 1
			if partial < smallest:
				displaced = bag[index]
				smallest = partial
		for unit in smallest: remove(displaced)
	bag.append("phone")
	return displaced


## InventoryRules.add + items.js inventoryAdd messages.
func add(id: String) -> bool:
	if not _items().has(id):
		return false
	if not can_add(id):
		if not has(id): _say("我：装不下了。")
		elif stackable(id): _say("我：这一叠满了。要再拿「%s」，还需要一格。" % item_name(id))
		return false
	if has(id): counts[id] = count(id) + 1
	else: bag.append(id)
	_say("我：拿到了「%s」。" % item_name(id))
	return true


func remove(id: String) -> bool:
	var i := bag.find(id)
	if i < 0 or is_bound(id):
		return false
	var quantity := count(id)
	if quantity > 1:
		if quantity == 2: counts.erase(id)
		else: counts[id] = quantity - 1
		return true
	bag.remove_at(i)
	for k in 2:
		if hot[k] == id:
			hot[k] = null
	if id == "torch":
		torch_on = false
	if id == "brolly":
		brolly_up = false
	if not has(id): item_depleted.emit(id)
	return true


## items.js dropSelected: the item is put down. The app then leaves it on the ground (place_on_ground) where
## that is allowed; the unique portal materials can also be taken again from where they were found, so a
## wrong drop cannot cut a route (the app clears the facility flag).
func drop(id: String) -> bool:
	if not remove(id):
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


## Pick a ground item up through the ordinary bag rules: a full bag or a second copy leaves it where it lies.
func pick_up(index: int) -> String:
	if index < 0 or index >= ground.size():
		return ""
	var id := String(ground[index]["id"])
	if has(id) and not stackable(id):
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
func use(id: String, tsec: float) -> Dictionary:
	if not has(id):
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
			remove("pill")
			return {"hand_action": "pill", "notice": "我：药片很苦。手慢慢不抖了。", "toast": "药片咽下去了 · 作用持续 %s 秒" % String.num(pill_t, 3)}
		"snack":
			snack_t = float(_campus.get("stamina", {}).get("snack_sec", 30)) * _factor(0.15)
			remove("snack")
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


# ---- loot placed in the scene ----

func _sites_for(world: String) -> Dictionary:
	if not _loot_sites.has(world):
		_loot_sites[world] = CampusLoot.sites(_rooms.get(world, {}), _campus)
	return _loot_sites[world]


## Before a region is shown for the first time, fill a sparse selection of its
## furniture sites. Persist the result so revisits, reloads and other players
## cannot reroll the stock.
func stock_room(world: String, already_owns: Callable = Callable()) -> void:
	if not _rooms.has(world) or stocked_rooms.has(world): return
	stocked_rooms[world] = true
	var room: Dictionary = _rooms[world]
	var sites := _sites_for(world)
	var free: Array[String] = []
	for key: String in sites:
		if not desk_used.has(key) and not pending_loot.has(key): free.append(key)
	if world == "teach1" and not hw_taken:
		var near_class: Array[String] = free.filter(func(key: String) -> bool:
			var cell := key.split(":")
			return int(cell[1]) > 44 and int(cell[2]) < 14 and String(room.grid[int(cell[2])])[int(cell[1])] == "d")
		_reserve_site(free, near_class, "teach1:47:7", "hw", already_owns, sites)
	elif bool(room.get("flags", {}).get("principal", false)):
		var office: Array[String] = free.filter(func(key: String) -> bool: return int(key.get_slice(":", 1)) < 9)
		_reserve_site(free, office, "admin5:4:5", "key", already_owns, sites)
		_reserve_site(free, office, "admin5:2:2", "roomkey", already_owns, sites)
		_reserve_site(free, office, "admin5:6:2", "atlas", already_owns, sites)
	elif world == "lab3":
		_reserve_site(free, free, "lab3:47:13", "usb", already_owns, sites)
	if world == "teach1":
		for key: String in free.duplicate():
			if String(room.grid[int(key.get_slice(":", 2))])[int(key.get_slice(":", 1))] == "T":
				pending_loot[key] = "chalk"
				free.erase(key)
	var table: Array = _campus.get("lab_loot", {}).get(str(int(room.get("floor", 0))), []) if room.get("host") == "lab" else _campus.get("desk_loot", [])
	var density := 8 if room.get("host") == "teach" else 3
	var slots := mini(free.size(), ceili(float(sites.size()) / density))
	var rng := RandomNumberGenerator.new()
	rng.seed = ("%s:%s" % [_rng.seed, world]).hash()
	for _i in slots:
		var site: String = free.pop_at(rng.randi_range(0, free.size() - 1))
		var roll := rng.randf()
		var item := "elixir" if room.get("flags", {}).get("principal", false) and roll < .06 else _roll(table, roll)
		if not item.is_empty() and item != "usb": pending_loot[site] = item


func _reserve_site(free: Array[String], group: Array[String], preferred: String, item: String, already_owns: Callable, sites: Dictionary) -> void:
	if pending_loot.values().has(item): return
	if already_owns.is_valid():
		if already_owns.call(item): return
	elif has(item) or ground.any(func(entry: Dictionary) -> bool: return entry["id"] == item):
		return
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
	var sites := _sites_for(world)
	for key: String in sites:
		var item: Variant = pending_loot.get(key)
		if not item is String or not _items().has(item): continue
		var at: Vector3 = sites[key]
		entries.append({"site": key, "id": item, "world": world, "x": at.x, "y": at.y, "z": at.z})
	return entries


## Consume the particular site's item only once it fits in the bag.
func pick_up_loot(entry: Dictionary) -> String:
	var site := String(entry.get("site", ""))
	var item := String(entry.get("id", ""))
	if not pending_loot.has(site) or pending_loot[site] != item: return ""
	if has(item) and not stackable(item):
		_say("我：已经带着「%s」了，先留在这里。" % item_name(item))
		return ""
	if not add(item): return ""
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
