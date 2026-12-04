class_name DreamWakeCut
extends Node3D
## A private camera in the returned classroom. Nothing here advances the school clock.
signal finished
const SECONDS := 2.4
var on := false
var remaining := 0
var time := 0.0
var camera: Camera3D
var hands: Array[Node3D] = []
var _student_hands: HandsView
var _player: PlayerController
var _ui: GameUI
var _audio: AudioFx
var _seat := Vector3.ZERO
var _yaw := 0.0
var _paused := false
var _paused_before := false
var _reduced := false
var _heard := {}


func begin(actor: PlayerController, ui: GameUI, audio: AudioFx, left: int, freeze: bool, reduced: bool, character: String = StudentCast.DEFAULT) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = actor
	_ui = ui
	_audio = audio
	remaining = left
	_reduced = reduced
	_paused = freeze
	_paused_before = get_tree().paused
	if freeze: get_tree().paused = true
	_player.enabled = false
	_player.clear_input()
	_seat = _player.global_position
	_yaw = _player.global_rotation.y
	camera = Camera3D.new()
	camera.fov = actor.camera.fov
	camera.near = actor.camera.near
	add_child(camera)
	camera.make_current()
	_student_hands = HandsView.new()
	camera.add_child(_student_hands)
	_student_hands.set_character(character)
	_student_hands.pose_at("wake", 0.0)
	for side: String in ["L", "R"]:
		hands.append(_student_hands.hand_node(side))
	if _audio: _audio.duck(SECONDS)
	ui.cut_mode(true)
	on = true
	apply_frame(0)


func _sound(key: String, sound: String, gain: float) -> void:
	if _heard.has(key) or _audio == null: return
	_heard[key] = true
	_audio.play(sound,{"k":gain,"owner":"dream_wake"})


func apply_frame(t: float) -> void:
	var rise := RealityWake.lift((t-.4)*2)
	var eye := RealityWake.seated_eye(_seat,rise,_yaw)
	var glance := sin(PI*smoothstep(1.2,1.7,t))*.24 - sin(PI*smoothstep(1.59,2.06,t))*.18
	camera.global_position = eye
	camera.global_rotation = Vector3(lerpf(-1.05,-.04,rise)-.82*smoothstep(2,2.35,t),_yaw+glance,0)
	_ui.cut_fade(1.0-smoothstep(.4,.64,t))
	_ui.cut_flash(0 if _reduced else .33*smoothstep(.4,.54,t)*(1-smoothstep(.54,1.18,t)))
	_student_hands.visible = t >= 2.0
	if _student_hands.visible:
		_student_hands.pose_at("wake", .12 + .50 * smoothstep(2.0, 2.34, t))
		if remaining == 0:
			for i in hands.size():
				hands[i].position.x += sin(t * 68.0 + i) * .004
	if t >= .4:
		_sound("rise","foley.wake",.65)
		_sound("breath","threat.breath",.47)
	if t >= 1.2: _sound("pulse","threat.heartLow",.44)


func _process(dt: float) -> void:
	if not on: return
	time += dt
	if time >= SECONDS: finish()
	else: apply_frame(time)


func _input(event: InputEvent) -> void:
	if not on: return
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		finish()


func finish() -> void:
	if not on: return
	cancel()
	finished.emit()


func cancel() -> void:
	if not on: return
	on = false
	if _audio: _audio.stop_owned("dream_wake")
	_ui.cut_fade(0)
	_ui.cut_flash(0)
	_ui.cut_mode(false)
	_player.camera.make_current()
	if _paused: get_tree().paused = _paused_before
