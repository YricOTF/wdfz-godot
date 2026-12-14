class_name PhoneModule
extends FeatureModule
## The phone, the school network and the 《网安仙人》 route, ported from the Web version (reference
## wd-fz.github.io@0bf508a): modules/phone-network/network.js (Mechanics run seed and attempt,
## PhoneNetwork device / connection / wireless / download, WhitelistSync from the phone, Termination),
## modules/cyber-route/terminal-ui.js (the lab3 computer menu and the terminal) with
## domain/phone-energy.js (PhoneEnergy) and domain/campus-terminal.js (CampusTerminal).
## The paper-plane game and the camera app are not ported. Context in, events out.

const STATE_VERSION := 1
const SURVIVE := 600.0
const CONNECT_REACH := 26.0

var run_seed := ""
var attempt_id := 1
var device: Dictionary = {}
var connection: Variant = null      # {x, y} of the lab3 computer
var puzzle: Dictionary = {}
var termination: Dictionary = {}
var terminal_open := false
var page := "home"           # the app open on the phone (PhoneNetwork.page)
# A cue belongs to the player who received it, even when the clock is shared.
var warned_wave := 0
var plane := PlaneGame.new()
var events: Array = []

var _rng := RandomNumberGenerator.new()
var _c: Dictionary = {}
var _kid: WudaKidModule


func _init(kid: WudaKidModule = null) -> void:
	_kid = kid


func module_id() -> StringName:
	return &"phone.network"


func state_version() -> int:
	return STATE_VERSION


func reset() -> void:
	warned_wave = 0
	device = PhoneEnergy.fresh()
	connection = null
	attempt_id = 1
	if run_seed == "":
		run_seed = CampusTerminal.base36(_rng.randi())
	puzzle = CampusTerminal.fresh(run_seed, attempt_id)
	termination = {"status": "idle", "requestId": null, "remaining": 0.0}
	terminal_open = false
	page = "home"
	plane.full_reset()
	events = []


func set_seed(value: int) -> void:
	_rng.seed = value
	run_seed = CampusTerminal.base36(int(_rng.randi()))
	puzzle = CampusTerminal.fresh(run_seed, attempt_id)


func capture() -> Dictionary:
	return {"run_seed": run_seed, "attempt_id": attempt_id, "device": device.duplicate(true), "puzzle": puzzle.duplicate(true),
		"termination": termination.duplicate(), "warned_wave": warned_wave, "random": RandomState.capture(_rng)}


func validate(data: Dictionary) -> String:
	if not (data.get("run_seed") is String) or String(data["run_seed"]).length() > 64 or not SaveSchema.is_integer(data.get("attempt_id"), 1, 1000000):
		return "手机状态无效"
	if not (data.get("device") is Dictionary) or not (data.get("termination") is Dictionary):
		return "手机状态无效"
	var t: Dictionary = data["termination"]
	if not SaveSchema.is_integer(data.get("warned_wave", 0), 0, SURVIVE): return "状态无效"
	if t.get("status") == "accepted":
		if not t.get("direct",false) is bool: return "状态无效"
		if t.get("requestId") != "%s:%d:shutdown" % [data["run_seed"], int(data["attempt_id"])] or not SaveSchema.number_in(t.get("remaining"), 0, SURVIVE):
			return "非法停机请求"
	return ""


func restore(data: Dictionary) -> void:
	warned_wave = int(data.get("warned_wave", 0))
	RandomState.restore(_rng, data)
	run_seed = String(data["run_seed"])
	attempt_id = int(data["attempt_id"])
	var d := PhoneEnergy.fresh()
	var src: Dictionary = data["device"]
	d["cipher"] = WhitelistAccess.encoded(run_seed) if src.get("cipher") == WhitelistAccess.encoded(run_seed) else ""
	d["road_map"] = src.get("road_map", false) == true
	d["initialized"] = bool(src.get("initialized", false))
	d["battery"] = clampf(float(src.get("battery", 0.0)), 0.0, 100.0)
	d["powered"] = bool(src.get("powered", false))
	d["warn20"] = bool(src.get("warn20", false))
	d["warn5"] = bool(src.get("warn5", false))
	for k: String in ["wireless", "download"]:
		var q: Variant = src.get(k)
		if q is Dictionary and q.get("status") in ["idle", "running", "paused", "complete"]:
			var target := 60.0 if k == "download" else clampf(float(q.get("target", 0.0)), 0.0, 600.0)
			if k == "download" or target >= 180.0:
				d[k] = {"status": q["status"], "target": target, "elapsed": clampf(float(q.get("elapsed", 0.0)), 0.0, target)}
				if k == "wireless" and q.has("run_seconds"):
					d[k]["run_seconds"] = clampf(float(q["run_seconds"]), 0.0, float(d[k]["elapsed"]))
				if d[k]["status"] == "complete" and float(d[k]["elapsed"]) < target:
					d[k]["status"] = "paused"
	d["network"] = bool(src.get("network", false)) and d["wireless"]["status"] == "complete"
	if not bool(d["network"]):
		d["download"] = {"status": "idle", "elapsed": 0.0, "target": 60.0}
	device = d
	connection = null
	puzzle = (data["puzzle"] as Dictionary).duplicate(true) if data.get("puzzle") is Dictionary and data["puzzle"].get("runSeed") == run_seed else CampusTerminal.fresh(run_seed, attempt_id)
	CampusTerminal.refresh_saved_reports(puzzle)
	termination = {"status": "idle", "requestId": null, "remaining": 0.0}
	var t: Dictionary = data["termination"]
	if t.get("status") == "accepted":
		termination = {"status": "accepted", "requestId": t["requestId"], "remaining": float(t["remaining"])}
		if t.get("direct",false): termination["direct"] = true
	terminal_open = false


## ctx: held (has the phone), classroom (in the own classroom), scene, x, y, dead.
func set_context(ctx: Dictionary) -> void:
	_c = ctx


func take_events() -> Array:
	var out := events
	events = []
	return out


func _emit(kind: String, payload: Dictionary = {}) -> void:
	var e := payload.duplicate()
	e["kind"] = kind
	events.append(e)


func _toast(text: String) -> void:
	_emit("toast", {"text": text})


func acquire() -> void:
	if bool(_c.get("held", false)) and not bool(device["initialized"]):
		device["initialized"] = true
		device["deviceId"] = run_seed + ":phone"


func available() -> bool:
	acquire()
	return bool(_c.get("held", false)) and bool(device["initialized"]) and bool(device["powered"]) and float(device["battery"]) > 0.0


func spend_charge(amount: float) -> bool:
	if not available() or amount <= 0.0 or float(device["battery"]) < amount: return false
	device["battery"] = float(device["battery"]) - amount
	var changes: Array = []
	PhoneEnergy.update_power(device, changes)
	_energy_feedback(changes)
	return true


func receive_charge(offered: float) -> float:
	if not bool(_c.get("held", false)) or offered <= 0.0: return 0.0
	acquire()
	var supplied := minf(offered, 100.0 - float(device["battery"]))
	device["battery"] = float(device["battery"]) + supplied
	var changes: Array = []
	PhoneEnergy.update_power(device, changes, true)
	_energy_feedback(changes)
	return supplied


func connected_computer() -> bool:
	if connection is Dictionary:
		var here := Vector2(float(_c.get("x", 0.0)), float(_c.get("y", 0.0)))
		if String(_c.get("scene", "")) != "lab3" or not bool(_c.get("held", false)) or here.distance_to(Vector2(float(connection["x"]), float(connection["y"]))) > CONNECT_REACH:
			connection = null
	return connection != null


func connect_at(x: float, y: float) -> bool:
	if not bool(_c.get("held", false)):
		_toast("需要一部手机")
		return false
	if String(_c.get("scene", "")) != "lab3":
		return false
	acquire()
	connection = {"x": x, "y": y}
	_toast("手机已接入电脑 · 离开附近会自动断开")
	return true


func disconnect_phone() -> void:
	connection = null
	terminal_open = false
	_toast("手机已断开")


func toggle_wireless() -> void:
	if not available():
		return
	var w: Dictionary = device["wireless"]
	if w["status"] == "complete":
		return
	if w["status"] == "running":
		w["status"] = "paused"
	else:
		if w["status"] == "idle":
			w["target"] = 180.0 + _rng.randf() * 420.0
			w["elapsed"] = 0.0
		w["status"] = "running"
	_emit("hand_action", {"action": "phone_tap", "item": "phone"})
	_emit("save")


func _factor(change: float) -> float:
	return _kid.factor(change) if _kid != null else 1.0


func task_remaining(task: String) -> float:
	var state: Dictionary = device[task]
	return maxf(0.0, float(state["target"]) - float(state["elapsed"])) * _factor(-.25 if task == "wireless" else -.15)


func wireless_remaining() -> float:
	return task_remaining("wireless")


func xor_screen() -> String:
	if not available() or not device.network: return "连接学校网络后才能打开密文。"
	var cipher := String(device.get("cipher",""))
	if cipher.is_empty(): return "请在机房终端读取 " + WhitelistAccess.FILE
	return "已从终端导入\n%s\n\n逐字节异或还原    %s" % [cipher,WhitelistAccess.decode(cipher)]


func download_map() -> bool:
	if not available() or not device.get("network",false) or device.get("road_map",false): return false
	if float(device.battery) <= 1 or not spend_charge(1): return false
	device.road_map = true
	_toast("离线公路图已保存，上车后自动导航。")
	_emit("save")
	return true


func navigating(held: bool) -> bool:
	return held and device.get("powered",false) and float(device.get("battery",0)) > 0 and device.get("road_map",false)


func navigation_tick(dt: float, held: bool) -> void:
	if dt <= 0 or not navigating(held): return
	device.battery = maxf(0, float(device.battery) - dt * .05 * _factor(-.15))
	var changes: Array = []
	PhoneEnergy.update_power(device, changes)
	_energy_feedback(changes)


func toggle_download() -> void:
	if not available() or not bool(device["network"]):
		return
	var t: Dictionary = device["download"]
	if t["status"] != "running" and t["status"] != "paused":
		return
	t["status"] = "paused" if t["status"] == "running" else "running"
	_emit("save")


func tick(dt: float, advance_shared: bool = true, game_minutes: float = 0.0) -> void:
	if not (dt > 0.0):
		return
	acquire()
	var held := bool(_c.get("held", false))
	var computer := held and connected_computer()
	var energy := {"held": held, "tech": bool(_c.get("tech", false)), "classroom": held and bool(_c.get("classroom", false)), "computer": computer,
		"wireless_speed": 1.0 / _factor(-.25), "download_speed": 1.0 / _factor(-.15),
		"drain_factor": _factor(-.15), "charge_factor": _factor(.15)}
	_energy_feedback(PhoneEnergy.advance(device, dt, energy))
	if computer and connection.get("charging", false) and not bool(_c.get("blackout", false)):
		receive_charge(game_minutes * 2.0)
	if advance_shared: tick_termination(dt)
	if terminal_open and (not available() or not connected_computer()):
		terminal_open = false


func _energy_feedback(changes: Array) -> void:
	for e: String in changes:
		match e:
			"wirelessSignal":
				_emit("reveal")
				_toast("无线破解暴露了当前位置 · 巡察者正在调查，尽快转移")
			"connected":
				_toast("手机：无线接入成功，开始安装容器")
			"downloaded":
				_toast("手机：容器已就绪，可连接机房电脑")
			"low20":
				_toast("手机电量不足 20%")
			"low5":
				_toast("手机电量不足 5%")
			"off":
				terminal_open = false
				_toast("手机电量耗尽")
			"on":
				_toast("手机已恢复开机")


## Shared countdown can progress independently of the operator's life and phone battery.
func tick_termination(dt: float) -> void:
	if dt > 0.0 and is_finite(dt) and termination["status"] == "accepted":
		var before := SURVIVE - float(termination.remaining)
		termination["remaining"] = maxf(0.0, float(termination["remaining"]) - dt)
		if float(termination["remaining"]) <= 1e-7 and not bool(_c.get("dead", false)):
			termination["status"] = "completed"
			termination["remaining"] = 0.0
			terminal_open = false
			_emit("ending", {"id": "cyber", "direct":termination.get("direct",false)})
		elif termination.get("direct",false) and not _c.get("dead",false):
			_pulse(before,SURVIVE - float(termination.remaining))


# Six seconds of warning before a position report. No repeated scare on resume.
const WAVES := [12, 70, 128, 180, 222, 264, 306, 348, 390, 420, 448, 476, 504, 532, 560, 588]


func _pulse(before: float, elapsed: float) -> void:
	for start: int in WAVES:
		if before < start and elapsed >= start and elapsed < start+6:
			var stage := 0 if start<180 else (1 if start<420 else 2)
			_emit("warning",{"wave":start, "stage":stage,"text":["广播：请留在原地，巡察员正在靠近。","广播：走廊已封闭。正在核对最后位置。","广播：我看见你了。"][stage]})
		elif before < start+6 and before >= start and elapsed >= start+6:
			_emit("sweep", {"wave":start})


func consume_warning(wave: int) -> bool:
	if wave <= 0 or warned_wave != wave: return false
	warned_wave = 0
	return true


func warning_light() -> float:
	if warned_wave == 0 or not termination.get("direct",false) or termination.status!="accepted": return 0.0
	var t := SURVIVE - float(termination.remaining) - warned_wave
	return sin(t * PI / 6.0) * .32 if t > 0 and t < 6 else 0.0

## Status line of the phone (the phone shell header).
func status_text() -> String:
	if not bool(_c.get("held", false)):
		return "没有手机"
	acquire()
	var w: Dictionary = device["wireless"]
	var d: Dictionary = device["download"]
	var wl: String = {"idle": "未开始", "running": "破解中 %d%%" % roundi(float(w["elapsed"]) / maxf(1.0, float(w["target"])) * 100.0), "paused": "已暂停", "complete": "已接入"}[w["status"]]
	var dl: String = {"idle": "未开始", "running": "下载中 %d%%" % roundi(float(d["elapsed"]) / 60.0 * 100.0), "paused": "已暂停", "complete": "已就绪"}[d["status"]]
	var tail := " · 服务器剩余 %d 秒" % ceili(float(termination["remaining"])) if termination["status"] == "accepted" else ""
	return "电量 %d%%%s · 无线 %s · 容器 %s%s" % [floori(float(device["battery"])), "" if bool(device["powered"]) else "（关机）", wl, dl, tail]


## The phone apps as one choice (PHONE.selectApp).
func phone_menu() -> void:
	if not available():
		_toast("手机已断电 · 充到 5% 后自动开机" if bool(_c.get("held", false)) else "没有手机")
		return
	var w: Dictionary = device["wireless"]
	var d: Dictionary = device["download"]
	_emit("choice", {"menu": "phone", "text": "校园手机\n" + status_text(), "labels": [
		"无线接入 · " + ("已完成" if w["status"] == "complete" else ("暂停破解" if w["status"] == "running" else "开始破解")),
		"巡察查询", "门禁同步", "容器 · " + ("已就绪" if d["status"] == "complete" else ("暂停下载" if d["status"] == "running" else ("继续下载" if d["status"] == "paused" else "等待网络"))), "收起手机"]})


func phone_choose(index: int) -> void:
	match index:
		0:
			toggle_wireless()
		1:
			_emit("location")
		2:
			if not available() or not bool(device["network"]):
				_toast("手机需要电量与学校网络连接")
			else:
				_emit("sync")
		3:
			toggle_download()


## The lab3 computer (PhoneNetwork.computerMenu).
func computer_menu(x: float, y: float, office: Dictionary = {}) -> void:
	var labels := ["玩贪吃蛇", "连接手机", "打开服务器终端", "断开手机", "为手机接通电源"]
	if office.get("note",false) and termination.status=="idle": labels.append("用便条接入 SSH（模拟）")
	_emit("choice", {"menu": "computer", "x": x, "y": y, "text": "机房电脑", "labels": labels})


func office_choose(office: Dictionary, x: float, y: float, index: int = -1) -> void:
	if _c.get("scene")!="lab3" or termination.status!="idle" or not office.get("note",false): return
	if Vector2(_c.x,_c.y).distance_to(Vector2(x,y)) > CONNECT_REACH: return
	if index < 0 or not OfficeRecord.accept(office,index):
		var card := OfficeRecord.question(office,run_seed)
		if index >= 0: card.text = "未通过，请重试。\n" + card.text
		card.merge({"menu":"office", "x":x, "y":y})
		_emit("choice",card)
		_emit("save")
		return
	termination = {"status":"accepted", "requestId":"%s:%d:shutdown" % [run_seed,attempt_id], "remaining":SURVIVE, "direct":true}
	_toast("停机确认。坚持十分钟。巡察者会沿广播声寻找你。")
	_emit("save")


func computer_choose(index: int, x: float, y: float) -> void:
	match index:
		0:
			_emit("rest_pc")
		1:
			connect_at(x, y)
		2:
			open_terminal(x, y)
		3:
			disconnect_phone()
		4:
			if bool(_c.get("blackout", false)):
				_toast("插线板没有电。")
			elif connect_at(x, y):
				connection["charging"] = true
				_toast("正在通过机房插线板充电。")


func open_terminal(x: float, y: float) -> bool:
	if not connected_computer():
		connect_at(x, y)
	if not connected_computer():
		_toast("请先在机房电脑旁连接手机")
		return false
	if not available() or not bool(device["network"]) or device["download"]["status"] != "complete":
		_toast("需要手机有电、接入网络并完成容器下载")
		return false
	terminal_open = true
	if (puzzle["history"] as Array).is_empty():
		puzzle["history"].append("模拟维护环境已连接。输入 help 或 cat /school/README。")
	_emit("terminal")
	_emit("hand_action", {"action": "keyboard", "contact": {"computer": [connection.x, connection.y]}})
	return true


## One line in the terminal (TerminalUI.execute). Returns the printed result.
func run_line(line: String) -> String:
	if not terminal_open:
		return ""
	if not available() or not connected_computer():
		terminal_open = false
		return ""
	if line.strip_edges() == "":
		return ""
	_emit("hand_action", {"action": "keyboard", "contact": {"computer": [connection.x, connection.y]}})
	var result := CampusTerminal.run(puzzle, line)
	if device.network and result.get("text") == WhitelistAccess.encoded(run_seed):
		device["cipher"] = result.text
		_toast("已导入手机的 XOR 工具")
	if result.get("request") == "shutdown" and not _submit():
		result = {"text": "请求未被接受，请重新校验。", "error": true}
	puzzle["history"].append("%s $ %s" % [puzzle["cwd"], line])
	puzzle["history"].append(String(result["text"]))
	puzzle["history"] = (puzzle["history"] as Array).slice(-40)
	_emit("save")
	return String(result["text"])


func _submit() -> bool:
	if termination["status"] == "accepted":
		return true
	if termination["status"] != "idle" or puzzle["validated"] == null:
		return false
	var id := "%s:%d:shutdown" % [run_seed, attempt_id]
	termination = {"status": "accepted", "requestId": id, "remaining": SURVIVE}
	_emit("record", {"id": "cyberRequest", "text": "停机请求已经被服务器接受。接下来必须存活十分钟，手机可以断开。", "kind": "验证", "source": "机房维护终端"})
	puzzle["acceptedRequestId"] = id
	return true


## Mechanics.dream: a dream wake is a new attempt; the device and the puzzle start over.
func dream(keep_charge: bool = false) -> void:
	attempt_id += 1
	var prior := device
	device = PhoneEnergy.fresh()
	if keep_charge:
		for key: String in ["battery", "powered", "warn20", "warn5"]: device[key] = prior[key]
	connection = null
	terminal_open = false
	acquire()
	puzzle = CampusTerminal.fresh(run_seed, attempt_id)
	termination = {"status": "idle", "requestId": null, "remaining": 0.0}
