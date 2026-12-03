class_name CooperativeRoom
extends RefCounted
## Network-independent room lifecycle. Peer IDs and credentials belong to the adapter.

const MAX_MEMBERS := 4
const RESERVATION_SECONDS := 60.0
const PAUSE_SECONDS := 120.0
const ENDINGS := ["face", "car", "portal", "dismissal", "cyber", "international", "beast", "inception"]
var epoch := ""
var phase := "lobby"
var members: Dictionary = {}
var host_id := ""
var capacity := MAX_MEMBERS
var minimum_loaded := 2
var rules_dlc := false
var difficulty := "easy"
var title := "好友的校园"
var tick := 0
var revision := 0
var paused_left := 0.0
var ending := ""
var debug_run := false
var _results: Dictionary = {}


func add_member(id: String, nickname: String, is_host: bool = false, wuda_armed: bool = false) -> String:
	if phase != "lobby": return "游戏已开始，仅原成员可以重连。"
	if id.is_empty() or members.has(id): return "成员身份重复。"
	if members.size() >= capacity: return "房间已满。"
	var display_name := nickname.strip_edges().left(24)
	if display_name.is_empty(): display_name = "同学"
	members[id] = {"name": display_name, "ready": false, "talent": "none", "character": "", "state": "lobby", "connected": true, "remaining": RESERVATION_SECONDS}
	if wuda_armed: members[id]["wuda_armed"] = true
	if is_host: host_id = id
	return ""


func ready(id: String, value: bool, talent: String) -> bool:
	if phase != "lobby" or not members.has(id): return false
	members[id]["ready"] = value
	members[id]["talent"] = talent
	return true


func select_character(id: String, character: String) -> String:
	if phase != "lobby" or not members.has(id) or not members[id]["connected"]: return "请在准备房间里选择角色。"
	if not StudentCast.valid(character): return "这个角色不存在。"
	for other: String in members:
		if other != id and members[other].get("character", "") == character: return "这名角色已由队友选择。"
	if members[id].get("character", "") != character:
		members[id]["character"] = character
		members[id]["ready"] = false
	return ""


## Reserve explicit choices first. Automatic roles are assigned in join order,
## including when restoring a checkpoint written before the cast was introduced.
func assign_characters() -> void:
	var available := StudentCast.IDS.duplicate()
	for member: Dictionary in members.values():
		available.erase(member.get("character", ""))
	for member: Dictionary in members.values():
		if not StudentCast.valid(member.get("character")):
			member["character"] = available.pop_front()


func can_start() -> bool:
	if phase != "lobby": return false
	var present := 0
	for id: String in members:
		var member: Dictionary = members[id]
		if not required_at_start(id, member, host_id): continue
		if not member["connected"] or not member["ready"]: return false
		present += 1
	return present >= minimum_loaded


func begin(new_epoch: String) -> bool:
	if not can_start() or new_epoch.is_empty(): return false
	assign_characters()
	epoch = new_epoch
	phase = "loading"
	for id: String in members:
		if required_at_start(id, members[id], host_id): members[id]["state"] = "loading"
	return true


## A restored spectator can reconnect at any time. The host still loads the campus.
static func required_at_start(id: String, member: Dictionary, host: String) -> bool:
	return member.get("state") != "departed" and (member.get("state") != "escaped" or id == host)


func loaded(id: String) -> void:
	if phase != "loading" or not members.has(id) or not members[id]["connected"] or members[id]["state"] != "loading": return
	members[id]["state"] = "alive"
	check_loaded()


func check_loaded() -> void:
	if phase != "loading": return
	var present := 0
	for id: String in members:
		var member: Dictionary = members[id]
		if not required_at_start(id, member, host_id): continue
		if member["state"] != "alive" or not member["connected"]: return
		present += 1
	if present >= minimum_loaded: phase = "playing"


func disconnect_member(id: String) -> void:
	if not members.has(id): return
	if phase == "lobby":
		members.erase(id)
		return
	members[id]["connected"] = false
	members[id]["remaining"] = RESERVATION_SECONDS
	if phase == "loading" and required_at_start(id, members[id], host_id): members[id]["state"] = "loading"
	check_loaded()


func reconnect(id: String) -> bool:
	if not members.has(id) or members[id]["state"] == "departed" or members[id]["connected"]: return false
	members[id]["connected"] = true
	members[id]["remaining"] = RESERVATION_SECONDS
	return true


func remove(id: String) -> void:
	if not members.has(id) or id == host_id: return
	if phase == "lobby": members.erase(id)
	else:
		members[id]["state"] = "departed"
		members[id]["connected"] = false
	if phase == "playing" and alive_ids().is_empty(): phase = "ended"


func alive_ids() -> Array:
	var ids: Array = []
	for id: String in members:
		if members[id]["state"] == "alive": ids.append(id)
	ids.sort()
	return ids


## Simulation time spent connected, retained across reconnects and checkpoints.
## Offline reservation and menus after the result are not participation time.
func record_participation(dt: float) -> void:
	if phase != "playing" or paused_left > 0.0: return
	for m: Dictionary in members.values():
		if not m["connected"] or m["state"] not in ["alive", "dead"]: continue
		if not m.has("participation"):
			m["participation"] = {"first_tick": tick, "last_tick": tick, "seconds": 0.0, "alive_seconds": 0.0}
		var record: Dictionary = m["participation"]
		record["last_tick"] = tick
		record["seconds"] += dt
		if m["state"] == "alive": record["alive_seconds"] += dt


func elapsed(dt: float) -> Array:
	var departed: Array = []
	if not is_finite(dt) or dt <= 0.0: return departed
	paused_left = maxf(0.0, paused_left - dt)
	for id: String in members:
		var m: Dictionary = members[id]
		if m["connected"] or m["state"] in ["escaped", "departed"]: continue
		m["remaining"] = maxf(0.0, float(m["remaining"]) - dt)
		if m["remaining"] <= 0.0:
			m["state"] = "departed"
			departed.append(id)
	if not departed.is_empty():
		check_loaded()
	if phase == "playing" and alive_ids().is_empty(): phase = "ended"
	return departed


func pause(id: String, value: bool) -> bool:
	if phase != "playing" or not members.has(id) or not members[id]["connected"]: return false
	if value and id != host_id: return false
	paused_left = PAUSE_SECONDS if value else 0.0
	return true


func escape(id: String, route: String) -> bool:
	if phase != "playing" or route not in ENDINGS or members.get(id, {}).get("state") != "alive": return false
	members[id]["state"] = "escaped"
	if ending.is_empty(): ending = route
	if alive_ids().is_empty(): phase = "ended"
	return true


func death(id: String) -> void:
	if not members.has(id): return
	members[id]["state"] = "dead"
	if alive_ids().is_empty(): phase = "ended"


func cached(id: String, sequence: int) -> Variant:
	return _results.get(id, {}).get(sequence)


func remember(id: String, sequence: int, result: Dictionary) -> void:
	if not _results.has(id): _results[id] = {}
	_results[id][sequence] = result.duplicate(true)
	while _results[id].size() > 256: _results[id].erase(_results[id].keys()[0])


func public_state() -> Dictionary:
	var public_members := members.duplicate(true)
	for member: Dictionary in public_members.values(): member.erase("wuda_armed")
	return {"revision": revision, "epoch": epoch, "phase": phase, "members": public_members, "host": host_id, "title": title, "minimum_loaded": minimum_loaded, "capacity": capacity, "difficulty": difficulty, "rules_dlc": rules_dlc, "tick": tick, "paused": paused_left, "ending": ending, "debug": debug_run}
