class_name CooperativeActor
extends RefCounted
## One personal rule session and pose. No device input, rendering, or transport.
const RUNTIME_FIELDS := {
	"phone.network": ["connection"], "story.paper_plane": ["s"], "story.window_gaze": ["s"], "campus.tales": ["_pending"], "dlc.campus_rules": ["_pending", "_knock_elapsed", "records"], "school.days": ["lesson_key"], "body.injury": ["fall", "treat"],
	"campus.facilities": ["_pending"], "story.routes": ["_pending"], "garage.world": ["_pending"],
	"story.broadcast": ["_pending"], "story.exchange": ["_pending"], "story.investigation": ["_pending"],
	"school.classmates": ["state"], "campus.marks": ["_pending"],
}
var id := ""
var session: GameSession
var pose := {"position": [0.0, 0.05, 0.0], "yaw": 0.0, "pitch": 0.0}
var scene_version := 1
var seamless_from := -1
var frame_yaw := 0.0
const MAX_INPUT_LEAD := 32
const INPUT_BUFFER_TICKS := 3
const MAX_QUEUED_INPUT_TICKS := 12
var input_sequence := -1
var processed_sequence := -1
var _inputs: Array[Dictionary] = []
var _tick_inputs := false
var _buffer_wait := 0
var command_sequence := -1
var input_age := 0.0
var input := {"x": 0.0, "y": 0.0, "yaw": 0.0, "pitch": 0.0, "run": false}
var held_phone := false
var atmos_surface := AtmosDirector.BLOCKED
var rest_cool: Dictionary = {}
var gesture_until := 0
var moving := false
var running := false
var choice: Dictionary = {}
var terminal := false
var mic := false
var phone_uid := ""
var tunnel_return: Dictionary = {}
var special_return: Dictionary = {}
var hidden_history: Dictionary = {}
var death_id := ""
var locker := LockerOverstay.new()
var activities := CooperativeActivities.new()
var vehicle := false
var own_seat := ""
var events: Array = []
var event_sequence := 0
var enter_cool := 0.0
var death_elapsed := 0.0
var leases: Array = []
var pending: Array = []


func feature(key: StringName) -> FeatureModule:
	return session.modules.get_module(key)


func branch() -> OtherworldBranch:
	return feature(&"story.otherworld_branch") as OtherworldBranch


func school() -> SchoolModule:
	return feature(&"school.day") as SchoolModule


func bag() -> InventoryModule:
	return feature(&"items.bag") as InventoryModule


func fate() -> StoryModule:
	return feature(&"story.death") as StoryModule


func wuda_kid() -> WudaKidModule:
	return feature(&"story.wuda_kid") as WudaKidModule


func entrance_exam() -> EntranceExam:
	return feature(&"school.entrance_exam") as EntranceExam


func talent() -> TalentModule:
	return feature(&"story.talent") as TalentModule


func watcher() -> PatrolModule:
	return feature(&"patrol.world") as PatrolModule


func location() -> String:
	return session.world_id


func point(rooms: Dictionary) -> Vector2:
	var p: Array = pose["position"]
	return CampusGeometry.to_world(rooms.get(location()), float(p[0]), float(p[2]))


func event(kind: String, data: Dictionary = {}) -> void:
	event_sequence += 1
	var e := data.duplicate(true)
	e["kind"] = kind
	e["seq"] = event_sequence
	events.append(e)
	while events.size() > 64: events.pop_front()


## Cosmetic events follow the same per-player sequence as the underlying accepted command.
func hand_action(action: String, item: String = "", contact: Dictionary = {}) -> void:
	event("hand_action", {"action": action, "item": item, "contact": contact, "scene": scene_version})


func clear_input() -> void:
	_inputs.clear()
	_buffer_wait = 0
	# Discarded samples cannot be retransmitted: acknowledge the discard so the
	# client can move past its prediction cap and send fresh input.
	processed_sequence = input_sequence
	held_phone = false
	atmos_surface = AtmosDirector.BLOCKED
	gesture_until = 0
	_neutral_input()


func _neutral_input() -> void:
	input["x"] = 0.0
	input["y"] = 0.0
	input["run"] = false
	input["vault"] = false
	input["steer"] = {}
	moving = false
	running = false


func accept_input(data: Dictionary) -> bool:
	if int(data.get("scene", -1)) != scene_version or int(data.get("seq", -1)) <= input_sequence: return false
	input_sequence = int(data["seq"])
	input_age = 0.0
	_tick_inputs = false
	_apply_input(data)
	return true


func queue_inputs(frames: Array, phone: bool = false, surface: int = AtmosDirector.WORLD) -> void:
	for data: Dictionary in frames:
		var seq := int(data["seq"])
		if seq <= input_sequence: continue
		if int(data["scene"]) == seamless_from:
			data["yaw"] = wrapf(float(data["yaw"]) + frame_yaw, -PI, PI)
			data["scene"] = scene_version
		if int(data["scene"]) != scene_version: continue
		input_sequence = seq
		input_age = 0.0
		held_phone = phone
		atmos_surface = surface if surface != AtmosDirector.PHONE or phone else AtmosDirector.BLOCKED
		_tick_inputs = true
		_inputs.append(data)
	# A burst after a stall must not play back half a second of stale intent.
	while _inputs.size() > MAX_QUEUED_INPUT_TICKS: _inputs.pop_front()


func consume_input(buffered: bool = false) -> void:
	if not _tick_inputs:
		processed_sequence = input_sequence
	elif _inputs.is_empty():
		_buffer_wait = 0
		_neutral_input()
	elif buffered and _buffer_wait < INPUT_BUFFER_TICKS and _inputs.size() < INPUT_BUFFER_TICKS:
		_buffer_wait += 1
		_neutral_input()
	else:
		_buffer_wait = INPUT_BUFFER_TICKS
		var sample: Dictionary = _inputs.pop_front()
		_apply_input(sample)
		processed_sequence = int(sample["seq"])


func _apply_input(data: Dictionary) -> void:
	input = {"x": float(data["x"]), "y": float(data["y"]), "yaw": float(data["yaw"]), "pitch": float(data["pitch"]), "run": bool(data["run"]), "vault": bool(data.get("vault", false)), "steer": data.get("steer", {})}


func travel(world: String, at: Dictionary, seamless: bool = false) -> void:
	seamless_from = scene_version if seamless else -1
	frame_yaw = wrapf(float(at["yaw"]) - float(pose["yaw"]), -PI, PI) if seamless else 0.0
	session.world_id = world
	pose = at.duplicate(true)
	scene_version += 1
	input["yaw"] = pose["yaw"]
	input["pitch"] = pose["pitch"]
	if seamless:
		for sample: Dictionary in _inputs:
			sample["scene"] = scene_version
			sample["yaw"] = wrapf(float(sample["yaw"]) + frame_yaw, -PI, PI)
	else: clear_input()
	choice.clear()
	terminal = false
	enter_cool = 1.0


func capture(checkpoint: bool = false) -> Dictionary:
	var history := events.filter(func(e: Dictionary) -> bool: return e.kind != "hand_action") if checkpoint else events
	var runtime := {}
	for key: String in RUNTIME_FIELDS:
		var m := feature(StringName(key))
		var extra := {}
		for property: String in RUNTIME_FIELDS[key]: extra[property] = m.get(property)
		if not extra.is_empty(): runtime[String(key)] = extra
	return {"session": session.capture(pose), "scene": scene_version, "seamless": seamless_from >= 0, "seat": own_seat, "input_seq": input_sequence, "command_seq": command_sequence,
		"life": {"dead": fate().dead, "ended": fate().ended, "fx": fate().death_fx, "msg": fate().death_msg, "source": fate().death_source,
			"wake": fate().wake_pending, "elapsed": death_elapsed, "id": death_id, "retargeted": fate().death_retargeted},
		"choice": choice.duplicate(true), "terminal": terminal, "mic": mic, "activities": activities.capture(), "phone_uid": phone_uid, "special_return": special_return.duplicate(true), "hidden_history": hidden_history.duplicate(), "tunnel_return": tunnel_return.duplicate(true), "locker": {"t": locker.t, "stage": locker.stage}, "vehicle": vehicle, "events": history.duplicate(true), "event_seq": event_sequence,
		"search": {}, "pending": pending.duplicate(true), "runtime": runtime.duplicate(true), "rest_cool": rest_cool.duplicate()}


func restore(data: Dictionary) -> void:
	session.restore(data["session"])
	pose = data["session"]["player"].duplicate(true)
	own_seat = String(data["seat"])
	school().assign_own_seat(own_seat)
	scene_version = int(data["scene"]) + 1
	seamless_from = -1
	var life: Dictionary = data["life"]
	fate().dead = bool(life["dead"])
	fate().ended = String(life["ended"])
	fate().death_fx = String(life["fx"])
	fate().death_msg = String(life["msg"])
	fate().death_source = String(life["source"])
	fate().wake_pending = bool(life["wake"])
	death_id = String(life.get("id", ""))
	fate().death_retargeted = bool(life.get("retargeted", false))
	death_elapsed = float(life["elapsed"])
	choice = data.get("choice", {}).duplicate(true)
	terminal = bool(data.get("terminal", false))
	mic = bool(data.get("mic", false))
	activities.restore(data.get("activities", {}))
	phone_uid = String(data.get("phone_uid", ""))
	special_return = data.get("special_return", {}).duplicate(true)
	hidden_history = data.get("hidden_history", {}).duplicate()
	tunnel_return = data.get("tunnel_return", {}).duplicate(true)
	locker.t = float(data.get("locker", {}).get("t", 0))
	locker.stage = int(data.get("locker", {}).get("stage", 0))
	vehicle = bool(data.get("vehicle", false))
	events = data.get("events", []).duplicate(true)
	event_sequence = int(data.get("event_seq", 0))
	rest_cool = data.get("rest_cool", (feature(&"campus.facilities") as FacilitiesModule).act_cool).duplicate()
	for key: String in rest_cool.keys():
		if not FacilitiesModule.SAN_ACTS.has(key): rest_cool.erase(key)
	pending = data.get("pending", []).duplicate(true)
	for key: String in data.get("runtime", {}):
		var m := feature(StringName(key))
		for property: String in data["runtime"][key]: m.set(property, data["runtime"][key][property])
	(feature(&"phone.network") as PhoneModule).terminal_open = terminal
	input["yaw"] = pose["yaw"]
	input["pitch"] = pose["pitch"]
	clear_input()
