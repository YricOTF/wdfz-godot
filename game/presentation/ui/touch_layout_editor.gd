class_name TouchLayoutEditor
extends Control
## A full-size preview of every touch control. Drag one to move it; the selected control's size and the
## controls' opacity are set in the top bar; the grid snaps centres to 2.5 %. Dragging edits a copy; only Done persists it.

signal saved(layout: Dictionary)
signal cancelled
const INK := Color("efefef")
var layout: Dictionary = {}
var percent := 100
var selected := "stick"
var snap_on := true
var _handles := {}
var _pointer := -2
var _active := ""
var _offset := Vector2.ZERO
var _rects := {}
var _buttons: HBoxContainer
var _bar: HFlowContainer
var _size_slider: HSlider
var _size_label: Label
var _alpha_slider: HSlider
var _snap: Button
var _grid: Control
var _preview := Rect2()
var _preview_scale := 1.0
var _safe_area := Rect2()


func _ready() -> void:
	name = "TouchLayoutEditor"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	layout = TouchLayout.normalize(layout)
	var back := ColorRect.new()
	back.color = Color(.035, .035, .035, .96)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	_grid = Control.new()
	_grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.draw.connect(_draw_grid)
	add_child(_grid)
	for id: String in TouchLayout.IDS:
		var h := Panel.new()
		h.name = id.capitalize() + "Handle"
		h.tooltip_text = TouchLayout.LABELS[id]
		h.accessibility_name = h.tooltip_text
		h.draw.connect(_draw_handle.bind(id, h))
		add_child(h)
		h.gui_input.connect(_drag.bind(id))
		_handles[id] = h
	_bar = HFlowContainer.new()   # wraps on narrow screens so every button stays reachable
	_bar.name = "EditorBar"
	_bar.add_theme_constant_override("h_separation", 10)
	_bar.add_theme_constant_override("v_separation", 6)
	add_child(_bar)
	_size_label = Label.new()
	_size_label.custom_minimum_size.x = 150
	_bar.add_child(_size_label)
	_size_slider = _slider(TouchLayout.SIZE_LIMITS[0], TouchLayout.SIZE_LIMITS[1], 5)
	_size_slider.name = "SizeSlider"
	_size_slider.value_changed.connect(func(v: float) -> void:
		var e: Dictionary = layout.get(selected, {})
		if e.is_empty():
			var c: Vector2 = (_rects[selected] as Rect2).get_center() / get_viewport_rect().size * 100.0
			e = {"x": c.x, "y": c.y}
		e["s"] = int(v)
		layout[selected] = e
		_refit())
	_bar.add_child(_size_slider)
	var alpha_label := Label.new()
	alpha_label.text = "透明度"
	_bar.add_child(alpha_label)
	_alpha_slider = _slider(TouchLayout.OPACITY_LIMITS[0], TouchLayout.OPACITY_LIMITS[1], 5)
	_alpha_slider.name = "OpacitySlider"
	_alpha_slider.value_changed.connect(func(v: float) -> void:
		layout["opacity"] = int(v)
		_refit())
	_bar.add_child(_alpha_slider)
	_snap = Button.new()
	_snap.name = "snap"
	_snap.toggle_mode = true
	_snap.custom_minimum_size = Vector2(96, 44)
	_snap.toggled.connect(func(on: bool) -> void:
		snap_on = on
		_snap.text = "网格吸附：开" if on else "网格吸附：关"
		_grid.queue_redraw())
	_bar.add_child(_snap)
	_buttons = HBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 8)
	for spec: Array in [["恢复默认", "reset"], ["取消", "cancel"], ["完成", "done"]]:
		var b := Button.new()
		b.text = spec[0]
		b.name = spec[1]
		b.custom_minimum_size = Vector2(84, 44)
		b.pressed.connect(func() -> void:
			match spec[1]:
				"reset":
					layout = {}
					_refit()
				"cancel": cancelled.emit()
				"done": saved.emit(TouchLayout.normalize(layout))
			)
		_buttons.add_child(b)
	_bar.add_child(_buttons)
	_bar.resized.connect(_refit.call_deferred)
	_snap.button_pressed = snap_on
	_snap.text = "网格吸附：开"
	get_viewport().size_changed.connect(_resized)
	_refit()


func _slider(lo: int, hi: int, step: int) -> HSlider:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.scrollable = false
	s.custom_minimum_size = Vector2(130, 44)
	return s


func _resized() -> void:
	_pointer = -2
	_active = ""
	_refit()


func _draw_handle(id: String, h: Panel) -> void:
	if id == "stick":
		h.draw_arc(h.size * 0.5, minf(h.size.x, h.size.y) * 0.36, 0.0, TAU, 40, INK, 1.5, true)
	elif id in ["hot1", "hot2"]:
		TouchActionButton.draw_slot(h, id, h.size * 0.5, minf(h.size.x, h.size.y) * 0.72, INK)
	else:
		var scale := 0.62 * (0.8 if id == "tasks" else 1.0)
		TouchActionButton.draw_symbol(h, id, h.size * 0.5, minf(h.size.x, h.size.y) * scale, INK)


func _style(on: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = INK if on else Color(1, 1, 1, 0.25)
	style.set_border_width_all(2 if on else 1)
	style.set_corner_radius_all(6)
	return style


func _refit() -> void:
	if not is_node_ready():
		return
	var view := get_viewport_rect().size
	_safe_area = UISkin.touch_safe_area(get_viewport())
	_bar.position = _safe_area.position + Vector2(8, 10)
	_bar.size = Vector2(_safe_area.size.x - 16, 0)
	var available := Vector2(_safe_area.size.x - 24, maxf(48.0, _safe_area.size.y - _bar.size.y - 32))
	_preview_scale = minf(available.x / view.x, available.y / view.y)
	var preview_size := view * _preview_scale
	var preview_origin := _safe_area.position + Vector2((_safe_area.size.x - preview_size.x) * 0.5, _bar.size.y + 22)
	_preview = Rect2(preview_origin, preview_size)
	_rects = TouchLayout.resolve(view, layout, percent, [TouchLayout.status_reserve(view, _safe_area.position)], _safe_area)
	var alpha := TouchLayout.opacity(layout)
	for id: String in TouchLayout.IDS:
		var rect: Rect2 = _rects[id]
		var h: Panel = _handles[id]
		h.position = _preview.position + rect.position * _preview_scale
		h.size = rect.size * _preview_scale
		h.add_theme_stylebox_override("panel", _style(id == selected))
		h.modulate.a = maxf(alpha, 0.48) if id != selected else 1.0
		h.queue_redraw()
	_size_label.text = "%s 大小 %d%%" % [TouchLayout.LABELS[selected], TouchLayout.size_of(layout, selected)]
	_size_slider.set_value_no_signal(TouchLayout.size_of(layout, selected))
	_alpha_slider.set_value_no_signal(int(alpha * 100.0))
	_grid.queue_redraw()


func _draw_grid() -> void:
	if not _preview.has_area(): return
	_grid.draw_rect(_preview, Color(0.075, 0.075, 0.075), true)
	if snap_on:
		for i in range(1, 40):
			var x := _preview.position.x + _preview.size.x * i / 40.0
			var y := _preview.position.y + _preview.size.y * i / 40.0
			_grid.draw_line(Vector2(x, _preview.position.y), Vector2(x, _preview.end.y), Color(1, 1, 1, 0.07))
			_grid.draw_line(Vector2(_preview.position.x, y), Vector2(_preview.end.x, y), Color(1, 1, 1, 0.07))
	var zone := TouchLayout.stick_area(get_viewport_rect().size, _rects["stick"]).intersection(_safe_area)
	zone = Rect2(_preview.position + zone.position * _preview_scale, zone.size * _preview_scale)
	_grid.draw_rect(zone, Color(1, 1, 1, 0.055), true)
	_grid.draw_rect(zone, Color(1, 1, 1, 0.25), false, 1)
	_grid.draw_string(get_theme_default_font(), zone.position + Vector2(6, 18), "移动起手区",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.65))


func select(id: String) -> void:
	selected = id
	_refit()


func _drag(event: InputEvent, id: String) -> void:
	var begin := false
	var end := false
	var point := Vector2.ZERO
	var index := -1
	if event is InputEventMouse:
		if event.device == -1:
			return
		point = get_global_mouse_position()
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			begin = event.pressed
			end = not event.pressed
	elif event is InputEventScreenTouch:
		index = event.index
		point = (_handles[id] as Control).get_global_transform() * event.position
		begin = event.pressed
		end = not event.pressed
	elif event is InputEventScreenDrag:
		index = event.index
		point = (_handles[id] as Control).get_global_transform() * event.position
	else:
		return
	if begin and _pointer == -2:
		_pointer = index
		_active = id
		selected = id
		_offset = point - (_preview.position + (_rects[id] as Rect2).get_center() * _preview_scale)
	if _pointer != index or _active != id:
		return
	var centre := (point - _offset - _preview.position) / _preview.size * 100
	if snap_on:
		centre = TouchLayout.snap(centre)
	var e: Dictionary = layout.get(id, {})
	e["x"] = centre.x
	e["y"] = centre.y
	layout[id] = e
	_refit()
	if end:
		var actual: Vector2 = (_rects[id] as Rect2).get_center() / get_viewport_rect().size * 100.0
		layout[id]["x"] = actual.x
		layout[id]["y"] = actual.y
		_pointer = -2
		_active = ""
	accept_event()
