class_name PlayerController
extends CharacterBody3D

signal interaction_requested(id: StringName)
signal interaction_rejected(reason: String)
## E pressed with no physical interactable in front: tile-based rules (campus) decide.
signal free_interaction_requested
signal focus_changed(prompt: String)
signal touch_sprint_changed(value: bool)

## Web version input.js SPD_WALK = 21 and SPD_RUN = 36.4 world units/s; 1 unit = 1/9 m.
@export var walk_speed := 21.0 / 9.0
@export var sprint_speed := 36.4 / 9.0
@export var mouse_sensitivity := 0.0025
@export var touch_sensitivity := 0.004

@onready var camera: Camera3D = %Camera
@onready var ray: RayCast3D = %InteractionRay

var enabled := false
## The cooperative flow samples, simulates and records one identical physics input.
var network_driven := false
## Explicit developer freeze is independent of menu pause and input ownership.
var debug_frozen := false
## Seated (old S.seated): the body stays on the chair, the view still turns.
var seated := false
## Hidden in a locker (old HIDE.on): no movement, the view still turns.
var hiding := false
## Sprint allowed by the stamina rules (input.js tired / STAM_BACK).
var can_sprint := true
var moving := false
var sprinting := false
## Snack (items.js): walking and running ×1.5 for 30 s.
var speed_multiplier := 1.0
var traction := 1.0
## The maze uses the original falling acceleration and terminal speed; ordinary scenes use project gravity.
var gravity_override := 0.0
var max_fall_speed := INF
var _touch_move := Vector2.ZERO
var _touch_sprint := false
var _keyboard_sprint_mode := GameSettings.SprintMode.HOLD
var _keyboard_sprint := false
## Timed interactions may temporarily take precedence over an aimed prop.
var priority_interaction: Callable
var _focus: WorldInteractable
var _prompt := ""
var view_motion := CameraMotion.new()
var _look_pitch := 0.0


func _unhandled_input(event: InputEvent) -> void:
	if not enabled or debug_frozen:
		return
	# Godot synthesizes device -1 mouse events for Control button taps.
	# Keep those for UI, but never capture/rotate the world camera with them.
	if event is InputEventMouse and event.device == -1:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		apply_look(event.screen_relative * mouse_sensitivity)
	elif _keyboard_sprint_mode == GameSettings.SprintMode.TOGGLE and event.is_action_pressed("sprint") and not event.is_echo() and not editing_text():
		_keyboard_sprint = not _keyboard_sprint
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact") and not event.is_echo():
		request_interaction()
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if not network_driven and enabled and not debug_frozen:
		step_movement(movement_axis(), run_requested(), delta)


func movement_axis() -> Vector2:
	if editing_text():
		_touch_move = Vector2.ZERO
		_keyboard_sprint = false
		if _touch_sprint: set_touch_sprint(false)
		return Vector2.ZERO
	return (Input.get_vector("move_left", "move_right", "move_forward", "move_back") + _touch_move).limit_length()


func run_requested() -> bool:
	var keyboard := _keyboard_sprint if _keyboard_sprint_mode == GameSettings.SprintMode.TOGGLE else Input.is_action_pressed("sprint")
	return keyboard or _touch_sprint


func set_keyboard_sprint_mode(mode: int) -> void:
	if mode == _keyboard_sprint_mode: return
	_keyboard_sprint_mode = mode
	_keyboard_sprint = false


func step_movement(direction: Vector2, run: bool, delta: float, jump: bool = false) -> void:
	if seated or hiding:
		# The seated body overlaps its chair (old S.seated skips moveBy entirely).
		velocity = Vector3.ZERO
		moving = false
		sprinting = false
		if not network_driven: _update_focus()
		return
	sprinting = run and direction.length() > 0.08 and can_sprint
	var before := global_position
	CharacterMotor.advance(self, direction, global_rotation.y, sprinting, speed_multiplier, delta, gravity_override if gravity_override > 0.0 else -get_gravity().y, max_fall_speed, walk_speed, sprint_speed, traction, jump)
	moving = Vector2(global_position.x - before.x, global_position.z - before.z).length() > 0.0001 / 9.0
	if not moving:
		sprinting = false
	if not network_driven: _update_focus()


## Movement input this frame (old updatePlayer: a seated player stands up when it exceeds 0.08).
func wants_move() -> bool:
	if not enabled or debug_frozen or editing_text():
		return false
	return (Input.get_vector("move_left", "move_right", "move_forward", "move_back") + _touch_move).length() > 0.08


func editing_text() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


func _update_focus() -> void:
	ray.force_raycast_update()
	var collider: Object = ray.get_collider()
	_focus = collider as WorldInteractable
	var next_prompt := _focus.prompt if is_instance_valid(_focus) else ""
	if next_prompt != _prompt:
		_prompt = next_prompt
		focus_changed.emit(_prompt)


func request_interaction() -> void:
	if not enabled or debug_frozen:
		return
	if seated or hiding or (priority_interaction.is_valid() and priority_interaction.call()):
		free_interaction_requested.emit()
		return
	_update_focus() # Never use a target cached before a teleport/pause.
	if is_instance_valid(_focus) and not _focus.interaction_id.is_empty():
		var reason := _focus.blocked_reason(self)
		if not reason.is_empty():
			interaction_rejected.emit(reason)
			return
		interaction_requested.emit(_focus.interaction_id)
	else:
		free_interaction_requested.emit()


func set_touch_move(value: Vector2) -> void:
	_touch_move = value.limit_length() if enabled and not debug_frozen else Vector2.ZERO


func set_touch_sprint(value: bool) -> void:
	_touch_sprint = value and enabled and not debug_frozen
	touch_sprint_changed.emit(_touch_sprint)


func look_from_touch(relative: Vector2) -> void:
	if enabled and not debug_frozen:
		apply_look(relative * touch_sensitivity)


func apply_look(delta: Vector2) -> void:
	rotation.y = wrapf(rotation.y - delta.x, -PI, PI)
	set_pitch(_look_pitch - delta.y)


func look_pitch() -> float:
	return _look_pitch


func set_pitch(value: float) -> void:
	_look_pitch = clampf(value, -1.4, 1.4)
	camera.rotation.x = _look_pitch + (-0.06 if seated else 0.0)


func update_view(dt: float, drop: float = 0.0, shake: float = 0.0) -> void:
	var size := get_viewport().get_visible_rect().size
	var view := view_motion.advance(dt, seated, moving, sprinting, drop, size.x / maxf(1.0, size.y), shake)
	camera.position.y = float(view["height"])
	camera.rotation.x = _look_pitch + float(view["pitch"])
	camera.fov = float(view["fov"])
	camera.near = float(view["near"])


func reset_view(drop: float = 0.0) -> void:
	view_motion.reset(seated)
	update_view(0.0, drop)


## A modal can release movement and look without cancelling a sprint toggle.
func clear_input(keep_sprint: bool = false) -> void:
	_touch_move = Vector2.ZERO
	if not keep_sprint:
		_keyboard_sprint = false
		set_touch_sprint(false)
	velocity = Vector3.ZERO
	moving = false
	sprinting = false
	_focus = null
	_prompt = ""
	focus_changed.emit("")


func capture_pose() -> Dictionary:
	return {
		"position": [position.x, position.y, position.z],
		"yaw": wrapf(rotation.y, -PI, PI),
		"pitch": _look_pitch,
	}


## Seamless move (campus door thresholds): keep held input and velocity direction.
func place(data: Dictionary, rebase_velocity: bool = false) -> void:
	var coordinates: Array = data["position"]
	position = Vector3(coordinates[0], coordinates[1], coordinates[2])
	# Stair/bridge portals can rotate the local coordinate frame. Carry momentum through
	# the same rotation as the view instead of sliding sideways for a frame after crossing.
	if rebase_velocity:
		velocity = velocity.rotated(Vector3.UP, wrapf(float(data["yaw"]) - rotation.y, -PI, PI))
	rotation = Vector3(0.0, float(data["yaw"]), 0.0)
	set_pitch(float(data["pitch"]))
	reset_physics_interpolation()


func has_focus() -> bool:
	return is_instance_valid(_focus)


func focus_prompt() -> String:
	return _focus.prompt if is_instance_valid(_focus) else ""


func restore_pose(data: Dictionary) -> void:
	clear_input()
	var coordinates: Array = data["position"]
	position = Vector3(coordinates[0], coordinates[1], coordinates[2])
	rotation = Vector3(0.0, float(data["yaw"]), 0.0)
	set_pitch(float(data["pitch"]))
	reset_view()
	reset_physics_interpolation()


## Gameplay effects use the current region's coordinates, like saves and rules.
func scene_camera_transform() -> Transform3D:
	return transform * camera.transform
