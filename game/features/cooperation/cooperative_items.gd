class_name CooperativeItems
extends RefCounted
## Shared world loot and stable instance IDs; each bag remains a personal module.
var ground: Array = []
## Protected overflow from death/departure, drained as soon as a ground slot opens.
var stash: Array = []
## One UID for a singleton, or an ordered array of UIDs for separate copies.
var owners: Dictionary = {}
var containers := {"desk_used": {}, "pending_loot": {}, "stocked_rooms": {}, "open_loot_sites": {},
	"key_miss": 0, "hw_taken": false, "identity_search": {}, "rng_seed": "1", "rng_state": "1"}
var _searches := {}
var serial := 0
var revision := 0
var phones_by_uid: Dictionary = {}


func current_uid(actor_id: String, item: String, unit: int = 0) -> String:
	var stored: Variant = owners.get(actor_id, {}).get(item, "")
	if stored is Array: return String(stored[unit]) if unit >= 0 and unit < stored.size() else ""
	return String(stored) if unit == 0 else ""


func _append_uid(own: Dictionary, item: String, uid: String) -> void:
	if not own.has(item):
		own[item] = uid
	elif own[item] is Array:
		own[item].append(uid)
	else:
		own[item] = [own[item], uid]


func unit_index(actor_id: String, item: String, uid: String) -> int:
	if uid.is_empty(): return -1
	var stored: Variant = owners.get(actor_id, {}).get(item, "")
	return stored.find(uid) if stored is Array else (0 if stored == uid else -1)


func take_uid(own: Dictionary, item: String, unit: int = 0) -> String:
	if own[item] is Array:
		var units: Array = own[item]
		var first := String(units.pop_at(unit))
		if units.size() == 1: own[item] = units[0]
		return first
	var only := String(own[item])
	own.erase(item)
	return only


func reconcile(a: CooperativeActor) -> void:
	while not stash.is_empty() and ground.size() < InventoryModule.GROUND_MAX:
		ground.append(stash.pop_front())
		revision += 1
	if not owners.has(a.id): owners[a.id] = {}
	if not a.bag().worn_pack.is_empty() and a.bag().pack_uid.is_empty():
		var entry := {}
		identify_pack(entry)
		a.bag().pack_uid = entry["uid"]
	var own: Dictionary = owners[a.id]
	for item: String in own.keys():
		if not a.bag().has(item): own.erase(item)
	for item: String in a.bag().bag:
		var units: Variant = own.get(item)
		var held: int = units.size() if units is Array else int(units != null)
		var wanted := a.bag().count(item)
		for i in range(wanted, held):
			take_uid(own, item)
		for i in range(held, wanted):
			serial += 1
			_append_uid(own, item, "item-%d" % serial)
	_sync_phone(a, String(own.get("phone", "")))
	a.bag().ground = ground
	a.bag().desk_used = containers["desk_used"]
	a.bag().pending_loot = containers["pending_loot"]
	a.bag().stocked_rooms = containers["stocked_rooms"]
	a.bag().open_loot_sites = containers["open_loot_sites"]
	a.bag().hw_taken = bool(containers["hw_taken"])
	var facility := a.feature(&"campus.facilities") as FacilitiesModule
	for material: String in ["coil", "lens", "vial"]:
		var exists := ground.any(_contains_item.bind(material)) or stash.any(_contains_item.bind(material))
		for bag: Dictionary in owners.values(): exists = exists or bag.has(material)
		if not facility.portal.get("open", false): facility.flags[material] = exists


func _contains_item(entry: Dictionary, id: String) -> bool:
	return entry["id"] == id or entry.get("contents", {}).get("bag", []).has(id)


func identify_pack(entry: Dictionary) -> void:
	if entry.has("uid"): return
	serial += 1
	entry["uid"] = "item-%d" % serial
	revision += 1


func _sync_phone(a: CooperativeActor, next: String) -> void:
	var phone := a.feature(&"phone.network") as PhoneModule
	if a.phone_uid != next:
		if not a.phone_uid.is_empty(): phones_by_uid[a.phone_uid] = phone.device.duplicate(true)
		if phones_by_uid.has(next):
			var saved := phone.capture()
			saved["device"] = phones_by_uid[next].duplicate(true)
			phone.restore(saved)
		elif not a.phone_uid.is_empty(): phone.device = PhoneEnergy.fresh()
		if not a.phone_uid.is_empty() or phones_by_uid.has(next):
			phone.connection = null
			phone.terminal_open = false
			a.terminal = false
		a.phone_uid = next
	if not next.is_empty():
		phone.device["deviceId"] = next
		phones_by_uid[next] = phone.device.duplicate(true)


func stock_room(a: CooperativeActor) -> void:
	a.bag().set_seed(int(containers["rng_seed"]))
	a.bag().stock_room(a.location(), _owns_loot)


func _owns_loot(id: String) -> bool:
	for own: Dictionary in owners.values():
		if own.has(id): return true
	for entry: Dictionary in ground + stash:
		if _contains_item(entry, id): return true
	return false


func start_search(a: CooperativeActor, cell: Array, at: Vector2) -> void:
	var key := "%s:%d:%d" % [a.location(), int(cell[0]), int(cell[1])]
	if _searches.has(key) and _searches[key] != a.id:
		a.event("notice", {"text": "队友正在翻找这里。"})
		return
	stock_room(a)
	if a.bag().start_search(a.location(), int(cell[0]), int(cell[1]), at):
		_searches[key] = a.id
		a.hand_action("drawer", "", {"cell": cell})


func tick_search(a: CooperativeActor, delta: float, at: Vector2) -> void:
	var b := a.bag()
	if not b.searching(): return
	b.identity_search = containers.get("identity_search", {})
	b.search_tick(delta, a.location(), at)
	if not b.searching():
		_finish_identity(a)
		cancel_search(a)
		for line: String in b.take_notices(): a.event("notice", {"text": line})


func cancel_search(a: CooperativeActor) -> void:
	a.bag().cancel_search()
	for key: String in _searches.keys():
		if _searches[key] == a.id: _searches.erase(key)


func search_identity_gap(a: CooperativeActor) -> void:
	a.bag().identity_search = containers.get("identity_search", {})
	a.bag().search_identity("gap")
	_finish_identity(a)


func _finish_identity(a: CooperativeActor) -> void:
	containers["identity_search"] = a.bag().identity_search
	reconcile(a)
	revision += 1


func pickup_loot(a: CooperativeActor, entry: Dictionary) -> void:
	var item := a.bag().pick_up_loot(entry)
	if item.is_empty(): return
	containers["hw_taken"] = a.bag().hw_taken
	reconcile(a)
	revision += 1
	if InventoryModule.is_pack(item):
		serial += 1
		a.bag().pack_uid = "item-%d" % serial
	else:
		a.hand_action("pickup", item, {"world": entry["world"], "site": entry["site"], "position": [entry.x, entry.y, entry.z]})
	a.event("sound", {"cue": "ui.pickup", "options": {}})


func drop(a: CooperativeActor, item: String, site: Dictionary = {}, offering: bool = false, unit: int = 0) -> bool:
	reconcile(a)
	var power := a.bag().battery(item)
	if (not offering and ground.size() >= InventoryModule.GROUND_MAX) or not a.bag().remove(item, unit): return false
	var uid := take_uid(owners[a.id], item, unit)
	var contact := {}
	if not offering:
		var p: Array = site.get("pose", a.pose)["position"]
		ground.append({"uid": uid, "id": item, "world": site.get("world", a.location()), "x": float(p[0]), "y": float(p[1]), "z": float(p[2])})
		if power >= 0.0: ground.back()["charge"] = power
		contact = {"world": site.get("world", a.location()), "position": p, "uid": uid}
	if item == "phone": _sync_phone(a, "")
	a.hand_action("drop", item, contact)
	revision += 1
	return true


func drop_pack(a: CooperativeActor, site: Dictionary, protect: bool = false) -> bool:
	if ground.size() >= InventoryModule.GROUND_MAX and not protect: return false
	reconcile(a)
	var entry := _detach_pack(a, site)
	if entry.is_empty(): return false
	if ground.size() < InventoryModule.GROUND_MAX: ground.append(entry)
	else: stash.append(entry)
	revision += 1
	a.event("notice", {"text": "书包已放下。"})
	return true


func _detach_pack(a: CooperativeActor, site: Dictionary) -> Dictionary:
	var p: Array = site.get("pose", a.pose)["position"]
	var change := a.bag().take_off_pack(site.get("world", a.location()), Vector3(p[0], p[1], p[2]))
	if change.is_empty(): return {}
	var moved := {}
	var hands := {}
	var own: Dictionary = owners[a.id]
	for id: String in own:
		var uids: Array = own[id] if own[id] is Array else [own[id]]
		for unit in uids.size():
			var destination := hands if change.kept.has(BagPacking.stack_key(id, unit)) else moved
			_append_uid(destination, id, uids[unit])
	owners[a.id] = hands
	var entry: Dictionary = change.entry
	entry["units"] = moved
	entry["pack_owner"] = a.id
	identify_pack(entry)
	_sync_phone(a, String(hands.get("phone", "")))
	return entry


func _wear_pack(a: CooperativeActor, entry: Dictionary) -> bool:
	if not a.bag().put_on_pack(entry): return false
	var old_hands: Dictionary = owners.get(a.id, {})
	var combined: Dictionary = entry.get("units", {}).duplicate(true)
	# The layout puts each hand's units after any copies already in the bag.
	for id: String in old_hands:
		for uid: String in (old_hands[id] if old_hands[id] is Array else [old_hands[id]]):
			_append_uid(combined, id, uid)
	owners[a.id] = combined
	_sync_phone(a, String(combined.get("phone", "")))
	return true


func pickup(a: CooperativeActor, uid: String, reachable: Callable) -> bool:
	for i in ground.size():
		var entry: Dictionary = ground[i]
		if entry["uid"] != uid: continue
		if not reachable.call(a, entry): return false
		if InventoryModule.is_pack(entry["id"]):
			if entry.get("pack_owner", a.id) != a.id:
				a.bag()._say("这只书包已有主人，请让原主人主动转让。")
				return false
			if not _wear_pack(a, entry): return false
			ground.remove_at(i)
			revision += 1
			return true
		if not a.bag().add(entry["id"], float(entry.get("charge", -1.0))): return false
		if not owners.has(a.id): owners[a.id] = {}
		_append_uid(owners[a.id], entry["id"], uid)
		if entry["id"] == "phone": _sync_phone(a, uid)
		ground.remove_at(i)
		a.hand_action("pickup", entry["id"], {"world": entry["world"], "position": [entry.x, entry.y, entry.z], "uid": uid})
		revision += 1
		return true
	return false


func store_in_pack(a: CooperativeActor, pack_uid: String, item: String, unit: int, reachable: Callable) -> String:
	for entry: Dictionary in ground:
		if entry["uid"] != pack_uid: continue
		if entry.get("pack_owner", a.id) != a.id or not reachable.call(a, entry):
			return "这只书包无法访问。"
		var reason := a.bag().transfer_into_pack(entry, item, unit)
		if not reason.is_empty(): return reason
		entry["pack_owner"] = a.id
		if not entry.has("units"): entry["units"] = {}
		_append_uid(entry["units"], item, take_uid(owners[a.id], item, unit))
		if item == "phone": _sync_phone(a, "")
		revision += 1
		return ""
	return "目标书包已不在原处。"


func transfer_pack(a: CooperativeActor, b: CooperativeActor, reachable: Callable) -> bool:
	if a == b or a.fate().over() or b.fate().over() or not reachable.call(a, b): return false
	var preview := a.bag().take_off_pack(a.location(), Vector3.ZERO, false)
	if preview.is_empty() or not b.bag().put_on_pack(preview["entry"], false): return false
	reconcile(a)
	reconcile(b)
	var entry := _detach_pack(a, {})
	if entry.is_empty(): return false
	entry["pack_owner"] = b.id
	if not _wear_pack(b, entry):
		_wear_pack(a, entry)
		return false
	revision += 1
	return true


func recover(a: CooperativeActor) -> void:
	reconcile(a)
	var site := _recovery_site(a)
	for item: String in a.bag().bag.duplicate():
		if a.bag().is_bound(item): continue
		var p: Array = site.get("pose", a.pose)["position"]
		for i in a.bag().count(item):
			var power := a.bag().battery(item)
			a.bag().remove(item)
			var entry := {"uid": take_uid(owners[a.id], item), "id": item, "world": site.get("world", a.location()), "x": p[0], "y": p[1], "z": p[2]}
			if power >= 0.0: entry["charge"] = power
			if ground.size() < InventoryModule.GROUND_MAX: ground.append(entry)
			else: stash.append(entry)
			revision += 1
		if item == "phone": _sync_phone(a, "")
	if not a.bag().worn_pack.is_empty(): drop_pack(a, site, true)


func _recovery_site(a: CooperativeActor) -> Dictionary:
	# A private instance disappears with its owner. Keep team items at its campus entrance.
	var world := ""
	var origin := {}
	if a.location() == MazeModule.ROOM:
		world = String(a.special_return.get("host", "teach")) + str(int(a.special_return.get("origin", 1)))
	elif a.location() == InceptionModule.ROOM:
		origin = (a.feature(&"story.inception") as InceptionModule).dream.get("from", {})
		world = String(origin.get("room", "dorm1"))
	if world.is_empty(): return {}
	var campus := a.feature(&"campus.world") as CampusModule
	var pose := campus.default_spawn(world)
	if origin.get("x") != null and origin.get("y") != null:
		var p := CampusGeometry.to_scene(campus.room(world), Vector2(origin["x"], origin["y"]))
		pose["position"] = [p.x, origin.get("floorY", 0), p.y]
	a.event("notice", {"text": "特殊空间消失了，随身物品留在校园入口，队友可以取回。"})
	return {"world": world, "pose": pose}


func transfer(a: CooperativeActor, b: CooperativeActor, item: String, reachable: Callable = Callable()) -> bool:
	reconcile(a)
	reconcile(b)
	if a.id == b.id or a.fate().over() or b.fate().over() or a.bag().is_bound(item) or not a.bag().has(item): return false
	var p: Array = a.pose["position"]
	var q: Array = b.pose["position"]
	var near: bool = reachable.call(a, b) if reachable.is_valid() else a.location() == b.location() and Vector3(p[0], p[1], p[2]).distance_to(Vector3(q[0], q[1], q[2])) <= 2.0
	if not near or not b.bag().add(item, a.bag().battery(item)): return false
	_append_uid(owners[b.id], item, take_uid(owners[a.id], item))
	if item == "phone":
		_sync_phone(a, "")
		_sync_phone(b, String(owners[b.id][item]))
	a.bag().remove(item)
	revision += 1
	return true


func restore_phone(a: CooperativeActor) -> void:
	var displaced := a.bag().restore_bound_phone()
	if displaced.is_empty(): return
	var own: Dictionary = owners[a.id]
	var world := "teach1" if a.location() in [MazeModule.ROOM, InceptionModule.ROOM] else a.location()
	var campus := a.feature(&"campus.world") as CampusModule
	var at: Array = a.pose["position"] if world == a.location() else campus.default_spawn(world)["position"]
	var id := String(displaced["id"])
	var entry := {"uid": take_uid(own, id, int(displaced["unit"])), "id": id, "world": world, "x": at[0], "y": at[1], "z": at[2]}
	if ground.size() < InventoryModule.GROUND_MAX: ground.append(entry)
	else: stash.append(entry)
	revision += 1


func capture() -> Dictionary:
	var devices := {}
	for own: Dictionary in owners.values():
		if own.has("phone"): devices[own["phone"]] = true
	for entry: Dictionary in ground + stash:
		if entry["id"] == "phone": devices[entry["uid"]] = true
		var packed_phone: String = entry.get("units", {}).get("phone", "")
		if not packed_phone.is_empty(): devices[packed_phone] = true
	for uid: String in phones_by_uid.keys():
		if not devices.has(uid): phones_by_uid.erase(uid)
	return {"phones": phones_by_uid.duplicate(true), "ground": ground.duplicate(true), "stash": stash.duplicate(true), "owners": owners.duplicate(true), "containers": containers.duplicate(true), "searches": {}, "serial": serial, "revision": revision}


func restore(data: Dictionary, rooms: Dictionary) -> void:
	phones_by_uid = data.get("phones", {}).duplicate(true)
	ground = data["ground"].duplicate(true)
	stash = data["stash"].duplicate(true)
	owners = data["owners"].duplicate(true)
	containers = data["containers"].duplicate(true)
	InventoryModule.restore_legacy_desk_finds(containers, rooms, containers["desk_used"])
	_searches.clear()
	if not containers.has("stocked_rooms"): containers["stocked_rooms"] = {}
	if not containers.has("open_loot_sites"): containers["open_loot_sites"] = {}
	serial = int(data["serial"])
	revision = int(data["revision"])
