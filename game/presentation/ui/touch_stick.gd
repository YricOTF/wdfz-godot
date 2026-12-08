class_name TouchStick
extends Control
## The finger that starts in the left zone owns movement until release, even across the centerline.

signal moved(value: Vector2)

var activation_area := Rect2()
var draw_bounds := Rect2()
var _finger := -1
var _value := Vector2.ZERO
var _origin := Vector2.ZERO
var _draw_origin := Vector2.ZERO
var _dragging := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree(): clear())


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _finger != -1 or not event is InputEventScreenTouch:
		return
	if not event.pressed or event.canceled or not activation_area.has_point(event.position):
		return
	_finger = event.index
	_origin = get_global_transform().affine_inverse() * event.position
	var bounds := draw_bounds if draw_bounds.has_area() else get_viewport_rect()
	var clearance := Vector2.ONE * (_draw_radius() + 6.0)
	var first := bounds.position + clearance
	var last := (bounds.end - clearance).max(first)
	var center: Vector2 = event.position.clamp(first, last)
	_draw_origin = get_global_transform().affine_inverse() * center
	get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if _finger == -1: return
	if event is InputEventScreenTouch and event.index == _finger and (not event.pressed or event.canceled):
		clear()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _finger:
		var position_local: Vector2 = get_global_transform().affine_inverse() * event.position
		var offset := position_local - _origin
		var dead_zone := clampf(_radius() * 0.14, 6.0, 11.0)
		var distance := offset.length()
		if distance > dead_zone: _dragging = true
		_value = offset.normalized() * clampf((distance - dead_zone) / (_radius() * 0.78), 0.0, 1.0)
		moved.emit(_value)
		queue_redraw()
		get_viewport().set_input_as_handled()


func _radius() -> float:
	return minf(size.x, size.y) * 0.46


func _draw_radius() -> float:
	return _radius() * 0.74


func clear() -> void:
	_finger = -1
	_dragging = false
	_value = Vector2.ZERO
	moved.emit(_value)
	queue_redraw()


func _draw() -> void:
	if not _dragging: return
	var radius := _draw_radius()
	var knob := _draw_origin + _value * radius * 0.58
	draw_circle(_draw_origin, radius, Color(0, 0, 0, 0.6), false, 2.0, true)
	draw_circle(_draw_origin, radius, Color(1, 1, 1, 0.37), false, 1.0, true)
	draw_circle(knob, radius * 0.22, Color(0, 0, 0, 0.65), false, 2.0, true)
	draw_circle(knob, radius * 0.22, Color(1, 1, 1, 0.72), false, 1.0, true)
