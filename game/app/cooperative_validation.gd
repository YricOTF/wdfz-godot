class_name CooperativeValidation
extends RefCounted
## Validate a complete candidate before changing any active cooperative session.


static func validate(data: Dictionary) -> String:
	if not LanProtocol.safe(data) or data.get("format") != "wdfz-godot-coop" or data.get("version") != 1: return "合作存档格式不兼容。"
	var revision: Variant = data.get("map_version", 1)
	if not SaveSchema.is_integer(revision, 1, SaveSchema.MAP_VERSION): return "合作存档的地图版本不兼容。"
	for key: String in ["room", "calendar", "actors", "items", "patrol", "gameplay", "leases"]:
		if not data.get(key) is Dictionary: return "合作存档缺少 " + key
	if not data["gameplay"].get("jump_committed", false) is bool: return "假结局状态无效。"
	var room: Dictionary = data["room"]
	var actors: Dictionary = data["actors"]
	if room.has("title") and (not room["title"] is String or String(room["title"]).length() > 32): return "合作房间名称无效。"
	if room.has("minimum_loaded") and not SaveSchema.is_integer(room["minimum_loaded"], 1, 2): return "合作加载人数无效。"
	if not room.get("members") is Dictionary or actors.size() < 2 or actors.size() > 4 or actors.size() != room["members"].size() or not actors.has(room.get("host")): return "合作成员表无效。"
	if room.get("difficulty") not in StoryModule.DIFFICULTIES or not room.get("epoch") is String: return "合作规则无效。"
	if not room.get("rules_dlc", false) is bool: return "合作规则怪谈开关无效。"
	if room.get("phase") not in ["loading", "playing", "ended"] or not SaveSchema.is_integer(room.get("capacity"), 2, 4): return "合作房间阶段无效。"
	if not SaveSchema.is_integer(room.get("tick"), 0, 2147483647): return "合作模拟时钟无效。"
	var calendar: Dictionary = data["calendar"]
	if not SaveSchema.number_in(calendar.get("tsec"), 0, 1500) or not SaveSchema.is_integer(calendar.get("day"), 1, 100000) or not SaveSchema.number_in(calendar.get("seconds"), 0, SaveSchema.MAX_SECONDS): return "合作日历无效。"
	var seats := {}
	var characters := {}
	var candidate := SessionFactory.create()
	var known := PackedStringArray(CampusData.rooms().keys())
	known.append("out")
	for c in range(49, 52): (candidate.modules.get_module(&"school.day") as SchoolModule).assign_own_seat("teach1:%d:11" % c)
	var common := {}
	for id: String in actors:
		var actor_data: Variant = actors[id]
		var member: Variant = room["members"].get(id)
		if not actor_data is Dictionary or not member is Dictionary or not member.get("name") is String or not member.get("connected") is bool or (member.get("talent") not in ["none", "watch"] and not TalentModule.DEF.has(member.get("talent"))): return "合作成员资料无效。"
		if member.has("character"):
			var character: Variant = member["character"]
			if not StudentCast.valid(character) or characters.has(character): return "合作角色分配无效。"
			characters[character] = true
		if not actor_data.get("session") is Dictionary or not actor_data.get("life") is Dictionary or not actor_data.get("seat") is String: return "合作角色状态无效。"
		if actor_data["session"].get("map_version", 1) != revision: return "合作成员与房主存档的地图版本不一致。"
		if member.has("character") and actor_data["session"].has("character") and member["character"] != actor_data["session"]["character"]: return "成员与个人存档的角色不一致。"
		if member.get("state") not in ["loading", "alive", "dead", "escaped", "departed"] or not SaveSchema.number_in(member.get("remaining"), 0, CooperativeRoom.RESERVATION_SECONDS): return "合作成员阶段无效。"
		if member.has("participation"):
			var record: Variant = member["participation"]
			if not record is Dictionary or not SaveSchema.is_integer(record.get("first_tick"), 0, 2147483647) or not SaveSchema.is_integer(record.get("last_tick"), int(record["first_tick"]), 2147483647): return "合作参与时段无效。"
			if not SaveSchema.number_in(record.get("seconds"), 0, SaveSchema.MAX_SECONDS) or not SaveSchema.number_in(record.get("alive_seconds"), 0, float(record["seconds"])): return "合作参与时长无效。"
		for key: String in ["choice", "search", "runtime"]:
			if not actor_data.get(key) is Dictionary: return "合作角色缺少 " + key
		if not actor_data.get("events") is Array or actor_data["events"].size() > 64 or not actor_data.get("pending") is Array or actor_data["pending"].size() > 32 or not actor_data.get("terminal") is bool or not actor_data.get("vehicle") is bool: return "合作操作状态无效。"
		for key: String in ["ended", "fx", "msg", "source"]:
			if not actor_data["life"].get(key) is String: return "合作生死资料无效。"
		if not actor_data["life"].get("id", "") is String or not actor_data["life"].get("retargeted", false) is bool: return "合作生死资料无效。"
		if member["state"] == "escaped" and actor_data["life"]["ended"] not in CooperativeRoom.ENDINGS: return "合作成员离校状态无效。"
		var rest: Variant = actor_data.get("rest_cool", {})
		if not rest is Dictionary: return "个人休息冷却无效。"
		for key: String in rest:
			if not FacilitiesModule.SAN_ACTS.has(key) or not SaveSchema.number_in(rest[key], 0, 1e9): return "个人休息冷却无效。"
		var seat := String(actor_data["seat"])
		if seats.has(seat) or not (candidate.modules.get_module(&"school.day") as SchoolModule).assign_own_seat(seat): return "合作座位重复或无效。"
		seats[seat] = true
		var error := candidate.validate(actor_data["session"], known)
		if not error.is_empty(): return "合作角色校验失败：" + error
		var branch: Dictionary = actor_data["session"]["modules"].get("story.otherworld_branch", {}).get("data", {})
		var world: String = actor_data["session"]["world_id"]
		if world == OtherworldBranch.MAZE and branch.get("stage") not in ["maze", "failed"]: return "追逐分支与所在场景不一致。"
		if world == OtherworldBranch.LAB and branch.get("stage") not in ["briefing", "server", "won", "failed"]: return "正常世界与所在场景不一致。"
		if not SaveSchema.is_integer(actor_data.get("scene"), 1, 2147483646) or not actor_data["life"].get("dead") is bool or not actor_data["life"].get("wake") is bool or not SaveSchema.number_in(actor_data["life"].get("elapsed"), 0, SaveSchema.MAX_SECONDS): return "合作生死状态无效。"
		var extension_error := _extensions(actor_data)
		if not extension_error.is_empty(): return extension_error
		var extra_error := _runtime(actor_data)
		if extra_error != "": return extra_error
		for key: StringName in CooperativeFactory.SHARED:
			var value: Variant = actor_data["session"]["modules"].get(String(key))
			var normalized := JSON.stringify(value)
			if common.has(key) and common[key] != normalized: return "共享世界在不同成员中不一致。"
			common[key] = normalized
	var inventory: Dictionary = data["items"]
	if not inventory.get("stash") is Array or not inventory.get("ground") is Array or not inventory.get("owners") is Dictionary or not inventory.get("containers") is Dictionary or not inventory.get("searches") is Dictionary: return "合作物品表无效。"
	if not inventory.get("phones", {}) is Dictionary or inventory.get("phones", {}).size() > 128: return "手机设备表无效。"
	if not InventoryModule.valid_identity_search(inventory["containers"].get("identity_search", {})): return "合作搜查记录无效。"
	var phone_validator := candidate.modules.get_module(&"phone.network") as PhoneModule
	for uid: String in inventory.get("phones", {}):
		var device: Variant = inventory["phones"][uid]
		if not device is Dictionary or device.get("deviceId") != uid or not SaveSchema.number_in(device.get("battery"), 0, 100): return "手机实例状态无效。"
		var probe := phone_validator.capture()
		probe["device"] = device
		if not phone_validator.validate(probe).is_empty(): return "手机设备状态无效。"
	var item_ids := {}
	if not SaveSchema.is_integer(inventory.get("serial"), 0, 2147483647) or not SaveSchema.is_integer(inventory.get("revision"), 0, 2147483647): return "合作物品版本无效。"
	var item_types: Dictionary = CampusData.campus()["items"]
	if not InventoryModule._validate_ground(inventory["ground"], item_types).is_empty(): return "合作地面物品无效。"
	var reserve_capacity := CooperativeRoom.MAX_MEMBERS * (BagPacking.MAX_RESERVE_ITEMS + BagPacking.LARGE_CAPACITY + BagPacking.HANDS + 1)
	if not InventoryModule._validate_ground(inventory["stash"], item_types, reserve_capacity).is_empty(): return "合作保管物品无效。"
	for entry: Dictionary in inventory["ground"] + inventory["stash"]:
		if entry.has("quantity"): return "合作地面与保管物品必须逐件编号。"
		if not entry.get("uid") is String or item_ids.has(entry["uid"]): return "合作物品编号重复。"
		item_ids[entry["uid"]] = true
		if entry.has("pack_owner") and (not InventoryModule.is_pack(entry["id"]) or not entry["pack_owner"] is String or not actors.has(entry["pack_owner"])):
			return "书包主人无效。"
		if InventoryModule.is_pack(entry["id"]) and not _record_items(entry.get("contents", {}), entry.get("units", {}), item_ids):
			return "地上书包的物品归属无效。"
	if inventory["owners"].size() != actors.size(): return "个人物品归属表不完整。"
	for id: String in actors:
		var ownership: Variant = inventory["owners"].get(id)
		var bag: Dictionary = actors[id]["session"]["modules"]["items.bag"]["data"]
		if bag.get("ground", []).any(func(entry: Dictionary): return entry.has("quantity")): return "个人地面记录包含未编号的物品。"
		if not _record_items(bag, ownership, item_ids): return "背包与物品归属不一致。"
		var pack_uid := String(bag.get("pack_uid", ""))
		if not pack_uid.is_empty():
			if item_ids.has(pack_uid): return "书包编号重复。"
			item_ids[pack_uid] = true
	for uid: String in item_ids:
		if not uid.begins_with("item-") or not uid.trim_prefix("item-").is_valid_int() or int(uid.trim_prefix("item-")) < 1 or int(uid.trim_prefix("item-")) > int(inventory["serial"]): return "合作物品序列无效。"
	for key: String in ["desk_used", "pending_loot"]:
		if not inventory["containers"].get(key) is Dictionary: return "合作容器无效。"
	if not SaveSchema.is_integer(inventory["containers"].get("key_miss"), 0, 1000000) or not inventory["containers"].get("hw_taken") is bool: return "合作容器抽取无效。"
	for key: String in ["rng_seed", "rng_state"]:
		if not inventory["containers"].get(key) is String or not String(inventory["containers"][key]).is_valid_int(): return "合作随机序列无效。"
	var watcher := CampusData.make_patrol()
	if not data["patrol"].get("patrol") is Dictionary or not watcher.validate(data["patrol"]["patrol"]).is_empty(): return "合作巡察状态无效。"
	if not data["patrol"].get("target") is String or (data["patrol"]["target"] != "" and not actors.has(data["patrol"]["target"])): return "合作巡察目标无效。"
	if not data["patrol"].get("reports") is Array or data["patrol"]["reports"].size() > 16 or not data["patrol"].get("permanent") is Dictionary: return "合作目击证据无效。"
	for key: String in ["regions", "lockers"]:
		if not data["patrol"].get(key) is Dictionary: return "合作巡察个人状态无效。"
	var warnings: Variant = data["patrol"].get("nightmare_warnings", {})
	if not warnings is Dictionary: return "合作巡察预警无效。"
	for id: Variant in warnings:
		var w: Variant = warnings[id]
		if not actors.has(id) or not w is Dictionary or not w.get("near") is bool or not SaveSchema.number_in(w.get("remaining"), 0.0, 3.6): return "合作巡察预警无效。"
	for report: Variant in data["patrol"]["reports"]:
		if not report is Dictionary or not actors.has(report.get("member")) or not report.get("signal") is Dictionary or not report["signal"].get("point") is Dictionary: return "合作报点目标无效。"
		if report["signal"].has("kind"):
			if not PatrolModule.valid_sense(report["signal"]): return "合作巡察感知记录无效。"
		elif not SaveSchema.number_in(report["signal"].get("remaining"), 0, 30): return "合作报点时限无效。"
		var point: Dictionary = report["signal"]["point"]
		if not point.get("scene") in known or not SaveSchema.number_in(point.get("x"), -100000, 100000) or not SaveSchema.number_in(point.get("y"), -100000, 100000): return "合作报点位置无效。"
	for key: String in inventory["searches"]:
		if not actors.has(inventory["searches"][key]): return "合作容器操作者不存在。"
	if not data.get("lease_info", {}) is Dictionary: return "合作占用记录无效。"
	for key: String in data.get("lease_info", {}):
		var info: Variant = data["lease_info"][key]
		if not info is Dictionary or info.get("resource_id") != key or data["leases"].get(key) != info.get("owner_member_id") or not info.get("operation_id") is String or not SaveSchema.is_integer(info.get("generation"), 1, 2147483647) or not SaveSchema.number_in(info.get("expires"), 0, SaveSchema.MAX_SECONDS): return "合作占用代次无效。"
	for key: String in data["leases"]:
		if not actors.has(data["leases"][key]): return "合作占用者不存在。"
	if not SaveSchema.number_in(room.get("paused"), 0, CooperativeRoom.PAUSE_SECONDS) or not room.get("debug") is bool: return "合作暂停状态无效。"
	return _gameplay(data["gameplay"], actors)


static func _record_items(contents: Dictionary, ownership: Variant, seen: Dictionary) -> bool:
	var items: Array = contents.get("bag", [])
	var distinct := {}
	for item: String in items: distinct[item] = int(distinct.get(item, 0)) + 1
	if not ownership is Dictionary or ownership.size() != distinct.size(): return false
	var counts: Dictionary = contents.get("counts", {})
	for item: String in distinct:
		var held: Variant = ownership.get(item)
		var amount := int(counts.get(item, distinct[item]))
		if amount == 1 and not held is String: return false
		if amount > 1 and (not held is Array or held.size() != amount): return false
		for uid: Variant in (held if held is Array else [held]):
			if not uid is String or seen.has(uid): return false
			seen[uid] = true
	return true


static func _runtime(a: Dictionary) -> String:
	for key: String in a["runtime"]:
		if not CooperativeActor.RUNTIME_FIELDS.has(key) or not a["runtime"][key] is Dictionary: return "合作附加状态模块无效。"
		for property: String in a["runtime"][key]:
			if property not in CooperativeActor.RUNTIME_FIELDS[key]: return "合作附加状态字段无效。"
			var value: Variant = a["runtime"][key][property]
			if property == "lesson_key" or (key == "campus.tales" and property == "_pending"):
				if not value is String: return "课堂任务编号无效。"
			elif key == "dlc.campus_rules" and property == "_knock_elapsed":
				if not SaveSchema.number_in(value, -1, 4): return "规则怪谈提示时间无效。"
			elif value != null and not value is Dictionary: return "合作进行中的操作无效。"
	var story_error := _personal_stories(a["runtime"])
	if not story_error.is_empty(): return story_error
	var phone: Variant = a["runtime"].get("phone.network", {}).get("connection")
	if phone != null and (not phone is Dictionary or not SaveSchema.number_in(phone.get("x"), -100000, 100000) or not SaveSchema.number_in(phone.get("y"), -100000, 100000)): return "手机连接位置无效。"
	var body: Dictionary = a["runtime"].get("body.injury", {})
	if body.get("treat") != null and (not body["treat"] is Dictionary or not SaveSchema.number_in(body["treat"].get("t"), 0, 60)): return "治疗进度无效。"
	if body.get("fall") != null:
		var fall: Dictionary = body["fall"]
		if not fall.get("kind") is String or not CampusData.rooms().has(fall.get("room")) or not SaveSchema.is_integer(fall.get("side"), -1, 1) or not SaveSchema.number_in(fall.get("t"), 0, 60) or not fall.get("from") is Dictionary: return "翻越状态无效。"
		for key: String in ["x", "y", "ang"]:
			if not SaveSchema.number_in(fall["from"].get(key), -100000, 100000): return "翻越起点无效。"
	var lesson := String(a["runtime"].get("school.days", {}).get("lesson_key", ""))
	if not lesson.is_empty() and not a["session"]["modules"]["school.days"]["data"]["lessons"].has(lesson): return "课堂任务不存在。"
	var job: Dictionary = a["search"]
	if not job.is_empty():
		if not CampusData.rooms().has(job.get("room")) or not SaveSchema.is_integer(job.get("c"), 0, 1000) or not SaveSchema.is_integer(job.get("r"), 0, 1000) or not SaveSchema.number_in(job.get("t"), 0, InventoryModule.SEARCH_SECONDS) or not SaveSchema.number_in(job.get("x"), -100000, 100000) or not SaveSchema.number_in(job.get("y"), -100000, 100000): return "搜索进度无效。"
	var choice: Dictionary = a["choice"]
	if not choice.is_empty():
		if choice.get("source") not in ["lift", "seat_card", "paper_gate", "pack_transfer", "battery", "boss_offer", "boss_abandon", "admin_form", "access_code"] and not CooperativeGameplay.SOURCES.has(choice.get("source")): return "选择来源无效。"
		if choice.get("source") == "access_code" and choice.get("channel") not in ["phone", "terminal"]:
			return "门禁同步来源无效。"
		if choice.get("source") == "pack_transfer" and (not choice.get("owner") is String or not choice.get("pack_uid") is String): return "书包转让内容无效。"
		if choice.get("source") == "paper_gate" and not choice.get("reference") is String: return "底联凭据无效。"
		if choice.get("source") == "seat_card" and choice.has("target"):
			if not RollcallCard.valid_slot(choice["target"]) or not choice.get("leave") is bool: return "座签选择无效。"
		if not choice.get("text") is String or not choice.get("labels") is Array or choice["labels"].size() > 40 or not SaveSchema.is_integer(choice.get("id"), 0, 2147483647): return "选择内容无效。"
		for label: Variant in choice["labels"]:
			if not label is String: return "选择文本无效。"
	if choice.has("remaining") and not SaveSchema.number_in(choice["remaining"], 0, 120): return "选择倒计时无效。"
	for event: Variant in a["events"]:
		if not event is Dictionary or not event.get("kind") is String or not SaveSchema.is_integer(event.get("seq"), 1, 2147483647): return "合作事件无效。"
	for pending: Variant in a["pending"]:
		if not pending is Dictionary or pending.get("kind") != "portal_ask" or not CampusData.rooms().has(pending.get("world")) or not SaveSchema.number_in(pending.get("left"), 0, 60): return "合作延时操作无效。"
	return ""


static func _personal_stories(runtime: Dictionary) -> String:
	for key: String in ["story.paper_plane", "story.window_gaze"]:
		if not runtime.get(key, {}).has("s"): continue
		var s: Variant = runtime[key]["s"]
		if not s is Dictionary: return "个人异象状态无效。"
		if key == "story.paper_plane":
			if not s.get("used") is bool or not SaveSchema.number_in(s.get("calm_until"), 0, SaveSchema.MAX_SECONDS): return "纸飞机状态无效。"
			if s.get("roll") != null and (not s["roll"] is Dictionary or not s["roll"].get("hit") is bool or s["roll"].get("kind") not in ["peace", "danger"]): return "纸飞机抽签无效。"
		else:
			if not SaveSchema.number_in(s.get("next"), 0, SaveSchema.MAX_SECONDS) or not SaveSchema.is_integer(s.get("n"), 0, 1000000) or not SaveSchema.is_integer(s.get("escaped"), 0, 1000000): return "窗内视线计数无效。"
		var ev: Variant = s.get("ev")
		if ev == null: continue
		if not ev is Dictionary or not CampusData.rooms().has(ev.get("room")): return "个人异象场景无效。"
		for field: String in ["c", "r"]:
			if not SaveSchema.is_integer(ev.get(field), 0, 1000): return "个人异象窗口无效。"
		if not SaveSchema.number_in(ev.get("t"), 0, SaveSchema.MAX_SECONDS): return "个人异象计时无效。"
		if key == "story.window_gaze":
			for field: String in ["contact", "pull", "away"]:
				if not SaveSchema.number_in(ev.get(field), 0, SaveSchema.MAX_SECONDS): return "窗内视线进度无效。"
			if not ev.get("pulled") is bool or not ev.get("escaped") is bool: return "窗内视线标记无效。"
		else:
			if ev.get("kind") not in ["peace", "danger"] or ev.get("phase") not in ["fly", "ground", "wait", "read", "aim", "flight", "hunt"] or not ev.get("text") is String: return "纸飞机阶段无效。"
			for field: String in ["lx", "ly"]:
				if not SaveSchema.number_in(ev.get(field), -100000, 100000): return "纸飞机落点无效。"
			if ev.get("phase") == "flight":
				if not ev.get("f") is Dictionary or not ev["f"].get("clean") is bool or not SaveSchema.number_in(ev.get("limit"), 0, 1000): return "纸飞机飞行状态无效。"
				for field: String in ["x", "y", "h", "yaw", "pitch"]:
					if not SaveSchema.number_in(ev["f"].get(field), -100000, 100000): return "纸飞机飞行坐标无效。"
	var records: Variant = runtime.get("dlc.campus_rules", {}).get("records", {})
	if not records is Dictionary or records.size() > 64: return "合作规则怪谈记录无效。"
	for id: String in records:
		var record: Variant = records[id]
		if not id.begins_with("rules.") or not record is Dictionary or not SaveSchema.number_in(record.get("at"), 0, SaveSchema.MAX_SECONDS * 1000) or not record.get("ver") is String: return "合作规则怪谈记录内容无效。"
	return ""


static func _gameplay(g: Dictionary, actors: Dictionary) -> String:
	for key: String in ["lifts", "lift_engines", "lift_owners", "lift_riders", "radio_job", "pending", "extra"]:
		if not g.get(key) is Dictionary: return "合作玩法状态缺少 " + key
	for key: String in ["driver", "termination_owner", "anomaly_owner"]:
		if not g.get(key) is String or (g[key] != "" and not actors.has(g[key])): return "合作任务负责人无效。"
	for key: String in ["passengers", "anomaly_participants"]:
		if not g.get(key) is Array or g[key].size() > 4: return "合作参与名单无效。"
		for id: Variant in g[key]:
			if not actors.has(id): return "合作参与者不存在。"
	if not SaveSchema.is_integer(g.get("anomaly_round"), 0, 2147483647): return "合作异象序列无效。"
	var lift := ElevatorModule.new(CampusData.rooms())
	for host: String in ElevatorModule.HOSTS:
		if host == "admin" and not g.lift_engines.has(host) and not g.lifts.get("lifts", {}).has(host): continue
		if not g["lift_engines"].get(host) is Dictionary or not lift.validate(g["lift_engines"][host]).is_empty(): return "合作电梯无效。"
	var extra: Dictionary = g["extra"]
	for key: String in ["radio", "escort_lag", "escort_lost"]:
		if not extra.get(key) is Dictionary: return "合作路线状态缺少 " + key
	if not extra.get("cyber_unlocked", false) is bool or not extra.get("qualified", {}) is Dictionary: return "合作停机出口状态无效。"
	if not extra["radio"].get("held") is bool or not SaveSchema.number_in(extra["radio"].get("progress"), 0, 60): return "广播进度无效。"
	if extra["radio"].get("origin") != null:
		var origin: Variant = extra["radio"]["origin"]
		if not origin is Dictionary or not SaveSchema.number_in(origin.get("x"), -100000, 100000) or not SaveSchema.number_in(origin.get("y"), -100000, 100000) or not SaveSchema.is_integer(origin.get("day"), 1, 100000): return "广播起点无效。"
	var job: Variant = extra.get("garage_job")
	if job != null:
		if not job is Dictionary or not job.get("cell") is String or not job.get("wire") is bool: return "车辆操作无效。"
		for key: String in ["x", "y", "t", "dur"]:
			if not SaveSchema.number_in(job.get(key), 0, 100000): return "车辆操作进度无效。"
	if not extra.get("garage_jobs", {}) is Dictionary: return "个人车辆操作表无效。"
	for id: String in extra.get("garage_jobs", {}):
		var work: Variant = extra["garage_jobs"][id]
		if not actors.has(id) or not work is Dictionary or not work.get("cell") is String or not work.get("wire") is bool: return "个人车辆任务无效。"
		for key: String in ["x", "y", "t", "dur"]:
			if not SaveSchema.number_in(work.get(key), 0, 100000): return "个人车辆计时无效。"
	for id: Variant in extra["escort_lag"]:
		if not actors.has(id) or not SaveSchema.number_in(extra["escort_lag"][id], 0, SaveSchema.MAX_SECONDS): return "队伍跟随时间无效。"
	for id: Variant in extra["escort_lost"]:
		if not actors.has(id) or not extra["escort_lost"][id] is bool: return "队伍跟随状态无效。"
	for host: String in g["lift_owners"]:
		if host not in ElevatorModule.HOSTS or not actors.has(g["lift_owners"][host]): return "电梯操作者无效。"
	for host: String in g["lift_riders"]:
		if host not in ElevatorModule.HOSTS or not _people(g["lift_riders"][host], actors): return "电梯乘客无效。"
	var radio_job: Dictionary = g["radio_job"]
	if not radio_job.is_empty():
		if not actors.has(radio_job.get("owner")) or not SaveSchema.is_integer(radio_job.get("index"), 0, 20) or not SaveSchema.number_in(radio_job.get("left"), 0, 120) or not _world(radio_job.get("world")) or not _pose(radio_job.get("pose")): return "广播工作进度无效。"
	for key: String in g["pending"]:
		if StringName(key) not in CooperativeFactory.SHARED or not g["pending"][key] is Dictionary: return "共享操作来源无效。"
	return ""


static func _people(value: Variant, actors: Dictionary) -> bool:
	if not value is Array or value.size() > 4: return false
	var seen := {}
	for id: Variant in value:
		if not id is String or not actors.has(id) or seen.has(id): return false
		seen[id] = true
	return true


static func _vector(value: Variant) -> bool:
	if not value is Array or value.size() != 3: return false
	for number: Variant in value:
		if not SaveSchema.number_in(number, -100000, 100000): return false
	return true


static func _pose(value: Variant) -> bool:
	return value is Dictionary and _vector(value.get("position")) and SaveSchema.number_in(value.get("yaw"), -TAU, TAU) and SaveSchema.number_in(value.get("pitch"), -PI, PI)


static func _world(value: Variant) -> bool:
	return value is String and (value == "out" or CampusData.rooms().has(value))


static func _extensions(a: Dictionary) -> String:
	if not a.get("mic", false) is bool or not a.get("phone_uid", "") is String: return "个人设备归属无效。"
	for key: String in ["tunnel_return", "special_return", "hidden_history"]:
		if not a.get(key, {}) is Dictionary: return "个人返程状态无效。"
	var back: Dictionary = a.get("tunnel_return", {})
	if not back.is_empty() and (not _world(back.get("world")) or not _pose(back.get("pose"))): return "隧道返程位置无效。"
	var special: Dictionary = a.get("special_return", {})
	if not special.is_empty() and (special.get("host") not in ElevatorModule.HOSTS or not SaveSchema.is_integer(special.get("origin"), 1, 5)): return "特殊电梯返程位置无效。"
	for id: String in a.get("hidden_history", {}):
		if id not in ["knife", "inception", "beast"] or not a["hidden_history"][id] is bool: return "个人隐藏经历无效。"
	var locker: Variant = a.get("locker", {"t": 0, "stage": 0})
	if not locker is Dictionary or not SaveSchema.number_in(locker.get("t"), 0, SaveSchema.MAX_SECONDS) or not SaveSchema.is_integer(locker.get("stage"), 0, 3): return "柜内计时无效。"
	var games: Variant = a.get("activities", {})
	if not games is Dictionary: return "个人小游戏无效。"
	if games.is_empty(): return ""
	if games.get("game") not in ["", "plane", "snake"] or not games.get("id") is String or not SaveSchema.number_in(games.get("elapsed"), 0, SaveSchema.MAX_SECONDS) or not SaveSchema.number_in(games.get("flash_at"), -100, SaveSchema.MAX_SECONDS) or not RandomState.valid(games.get("random")): return "小游戏会话无效。"
	var plane: Variant = games.get("plane")
	var snake: Variant = games.get("snake")
	if not plane is Dictionary or not snake is Dictionary: return "小游戏画面状态无效。"
	if plane.get("st") not in ["ready", "fly", "over"] or not plane.get("msg") is String or not plane.get("pipes") is Array or plane["pipes"].size() > 8: return "纸飞机状态无效。"
	for key: String in ["y", "vy", "t", "gain"]:
		if not SaveSchema.number_in(plane.get(key), -SaveSchema.MAX_SECONDS, SaveSchema.MAX_SECONDS): return "纸飞机参数无效。"
	if not SaveSchema.number_in(plane.get("cool"), 0, PlaneGame.COOL) or not SaveSchema.is_integer(plane.get("score"), 0, 100000): return "纸飞机奖励无效。"
	for pipe: Variant in plane["pipes"]:
		if not pipe is Dictionary or not SaveSchema.number_in(pipe.get("x"), -100, PlaneGame.W + 20) or not SaveSchema.number_in(pipe.get("gy"), 0, PlaneGame.H) or not pipe.get("pass") is bool: return "纸飞机障碍无效。"
	if not snake.get("body") is Array or snake["body"].size() > 256 or not snake.get("on") is bool or not snake.get("dead") is bool or not SaveSchema.is_integer(snake.get("score"), 0, 256): return "贪吃蛇状态无效。"
	if snake["on"] and snake["body"].is_empty(): return "贪吃蛇缺少玩家位置。"
	if not SaveSchema.number_in(snake.get("t"), 0, SnakeGame.STEP) or not SaveSchema.number_in(snake.get("cd"), -1, SnakeGame.COUNTDOWN): return "贪吃蛇计时无效。"
	for point: Variant in snake["body"] + [snake.get("food")]:
		if not _pair(point, 0, SnakeGame.N - 1): return "贪吃蛇位置无效。"
	for direction: Variant in [snake.get("dir"), snake.get("want")]:
		if direction == null: continue
		if not _pair(direction, -1, 1) or absi(int(direction[0])) + absi(int(direction[1])) != 1: return "贪吃蛇方向无效。"
	if snake.get("dir") == null: return "贪吃蛇缺少前进方向。"
	return ""

static func _pair(value: Variant, low: int, high: int) -> bool:
	return value is Array and value.size() == 2 and SaveSchema.is_integer(value[0], low, high) and SaveSchema.is_integer(value[1], low, high)
