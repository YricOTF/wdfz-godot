class_name TouchActionButton
extends Button
## BaseButton only handles the mouse emulated from the primary finger. Handle real
## touches as well, so actions work while another finger owns the stick or look pad.

var _finger := -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse and event.device == -1:
		accept_event() # Real touch below owns activation; do not activate twice.
		return
	if event is InputEventScreenTouch:
		if event.pressed and not disabled and _finger == -1:
			_finger = event.index
			button_down.emit()
		accept_event()


func _input(event: InputEvent) -> void:
	if _finger < 0:
		return
	if not is_visible_in_tree() or disabled:
		cancel_touch()
		return
	if event is InputEventScreenTouch and event.index == _finger and not event.pressed:
		_finger = -1
		get_viewport().set_input_as_handled()
		button_up.emit()
		if not event.canceled and get_global_rect().has_point(event.position):
			if toggle_mode: button_pressed = not button_pressed
			pressed.emit()
	elif event is InputEventScreenDrag and event.index == _finger:
		get_viewport().set_input_as_handled()


func cancel_touch() -> void:
	if _finger >= 0:
		_finger = -1
		button_up.emit()


var exhausted := false
var _symbol := ""
var slot_item: Texture2D
var slot_name := ""
var slot_selected := false


func set_symbol(symbol: String) -> void:
	if _symbol == symbol: return
	_symbol = symbol
	material = UISkin.monochrome() if symbol in ["hot1", "hot2"] else null
	queue_redraw()


func style_symbol(symbol: String) -> void:
	set_symbol(symbol)
	clip_text = true
	tooltip_text = text
	accessibility_name = text
	custom_minimum_size = Vector2(44, 44)
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled", &"focus"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for state: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color", &"font_disabled_color", &"font_focus_color"]:
		add_theme_color_override(state, Color.TRANSPARENT)
	button_down.connect(func() -> void:
		queue_redraw()
		if OS.has_feature("mobile"): Input.vibrate_handheld(18, 0.35))
	button_up.connect(queue_redraw)
	toggled.connect(func(_active: bool) -> void: queue_redraw())


func show_slot_item(texture: Texture2D, item_name: String) -> void:
	tooltip_text = "%s · %s" % [text, item_name if not item_name.is_empty() else "空"]
	accessibility_name = tooltip_text
	if slot_item == texture and slot_name == item_name: return
	slot_item = texture
	slot_name = item_name
	queue_redraw()


func _draw() -> void:
	if _symbol.is_empty(): return
	var highlighted := _finger >= 0 or button_pressed or has_focus()
	var ink := Color(1, 1, 1, 0.43 if exhausted else (1.0 if highlighted else 0.86))
	var extent := minf(size.x, size.y)
	if _symbol in ["hot1", "hot2"]:
		draw_slot(self, _symbol, size * 0.5, extent * 0.72, ink, slot_item, slot_name, highlighted or slot_selected)
		return
	var scale := 0.54
	if _symbol == "tasks": scale *= 0.8
	draw_symbol(self, _symbol, size * 0.5, extent * scale, ink)
	if highlighted:
		var edge := minf(size.x, size.y) * 0.35
		draw_line(size * 0.5 + Vector2(-4, edge), size * 0.5 + Vector2(4, edge), ink, 1.5, true)


static func draw_slot(canvas: Control, id: String, centre: Vector2, span: float, ink: Color,
		item: Texture2D = null, item_name: String = "", selected: bool = false) -> void:
	var rect := Rect2(centre - Vector2.ONE * span * 0.5, Vector2.ONE * span)
	canvas.draw_rect(rect.grow(1), Color(0, 0, 0, 0.78), false, 1.5)
	canvas.draw_rect(rect, Color(ink, 0.88 if selected else 0.42), false, 1.5 if selected else 1.0)
	if not item_name.is_empty():
		if item != null:
			var art_size := item.get_size()
			art_size *= span * 0.78 / maxf(art_size.x, art_size.y)
			canvas.draw_texture_rect(item, Rect2(centre - art_size * 0.5, art_size), false)
		else:
			var font := canvas.get_theme_default_font()
			var pixels := maxi(10, roundi(span * 0.28))
			canvas.draw_string(font, Vector2(rect.position.x, centre.y + pixels * 0.35), item_name.left(2),
				HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, pixels, ink)
		centre = rect.end - Vector2(6, 7)
		span *= 0.29
	else:
		span *= 0.65
	draw_symbol(canvas, id, centre, span, ink)


## The same line glyphs are used during play and in the layout preview. Coordinates are in a 24-unit square.
static func draw_symbol(canvas: Control, id: String, centre: Vector2, span: float, ink: Color) -> void:
	var paths: Array[PackedVector2Array] = []
	var dots: Array[Vector2] = []
	match id:
		"tasks":
			paths = [_path([12, 1, 23, 12, 12, 23, 1, 12, 12, 1]), _path([12, 7, 12, 12])]
			dots = [Vector2(12, 16)]
		"pause":
			paths = [_path([8, 4, 8, 20]), _path([16, 4, 16, 20])]
		"map":
			paths = [_path([2, 6, 8, 3, 16, 6, 22, 3, 22, 18, 16, 21, 8, 18, 2, 21, 2, 6]),
				_path([8, 3, 8, 18]), _path([16, 6, 16, 21])]
		"bag":
			paths = [_path([4, 10, 5, 7, 8, 5, 16, 5, 19, 7, 20, 10, 20, 21, 4, 21, 4, 10]),
				_path([9, 5, 9, 2, 15, 2, 15, 5]), _path([7, 18, 7, 12, 17, 12, 17, 18]), _path([13, 12, 13, 14])]
		"lesson":
			paths = [_path([4, 17, 4, 4, 21, 4, 21, 17, 4, 17]), _path([2, 17, 23, 17]),
				_path([8, 9, 16, 9]), _path([8, 12, 12, 12]), _path([10, 18, 7, 22]), _path([15, 18, 18, 22])]
		"manual":
			paths = [_path([12, 6, 3, 4, 3, 19, 12, 21, 21, 19, 21, 4, 12, 6, 12, 21])]
		"torch":
			paths = [_path([2, 9, 11, 9, 15, 6, 17, 6, 17, 18, 15, 18, 11, 15, 2, 15, 2, 9]),
				_path([5, 9, 5, 15]), _path([7, 12, 9, 12]), _path([15, 6, 15, 18]),
				_path([20, 7, 23, 5]), _path([20, 12, 24, 12]), _path([20, 17, 23, 19])]
		"hot1", "hot2":
			paths = [_path([9, 9, 12, 6, 12, 18]) if id == "hot1" else _path([8, 8, 10, 6, 15, 6, 17, 8, 17, 11, 8, 18, 17, 18])]
		"sprint":
			paths = [_path([4, 4, 11, 12, 4, 20]), _path([13, 4, 20, 12, 13, 20])]
		"interact":
			paths = [_path([9, 22, 5, 17, 4, 14, 5, 13, 7, 13, 9, 15, 9, 6, 10, 5, 12, 5,
				13, 6, 13, 12, 15, 11, 17, 12, 19, 12, 21, 14, 21, 17, 19, 22, 9, 22]),
				_path([6, 7, 4, 5]), _path([11, 2, 11, 0]), _path([16, 7, 18, 5])]
		"team":
			paths = [_path([3, 20, 5, 15, 9, 13, 13, 15, 15, 20]), _path([15, 13, 19, 15, 21, 20])]
			dots = [Vector2(9, 8), Vector2(17, 8)]
		"accelerate":
			paths = [_path([4, 15, 12, 7, 20, 15])]
		"brake":
			paths = [_path([6, 6, 18, 6, 18, 18, 6, 18, 6, 6])]
		"lift_close":
			paths = [_path([3, 6, 9, 12, 3, 18]), _path([21, 6, 15, 12, 21, 18]), _path([12, 4, 12, 20])]
	var origin := centre - Vector2.ONE * span * 0.5
	var scale := span / 24.0
	var stroke := clampf(span * 0.073, 1.65, 3.2)
	var shade := Color(0, 0, 0, ink.a * 0.72)
	for path: PackedVector2Array in paths:
		for i in path.size(): path[i] = origin + path[i] * scale
		canvas.draw_polyline(path, shade, stroke + 2, true)
		canvas.draw_polyline(path, ink, stroke, true)
	for dot: Vector2 in dots:
		var at := origin + dot * scale
		canvas.draw_circle(at, stroke + 1.0, shade, true, -1, true)
		canvas.draw_circle(at, stroke, ink, true, -1, true)


static func _path(values: Array) -> PackedVector2Array:
	var path := PackedVector2Array()
	for i in range(0, values.size(), 2): path.append(Vector2(values[i], values[i + 1]))
	return path
