class_name BackpackGrid
extends Control
## One tile per stack. Pointer motion only updates the drag preview and cell highlight.

signal picked(key: String)
signal placed(key: String, cell: int, rotated: bool)

const GAP := 3.0
const DRAG_DISTANCE := 8.0
const NO_POINTER := -2
const MOUSE_POINTER := -1
var reduce_motion := false
var scroll: ScrollContainer
var _tiles: Dictionary = {}
var _positions: Dictionary = {}
var _capacity := BagPacking.CAPACITY
var _columns := 4
var _rows := 4
var _step := 64.0
var _pointer := NO_POINTER
var _key := ""
var _press := Vector2.ZERO
var _point := Vector2.ZERO
var _grab := Vector2.ZERO
var _ghost: Button
var _rotated := false
var _target := -1
var _fits := false
var _last_drop: Array = []
var _moves: Array[Tween] = []


func _ready() -> void:
	set_process(false)


func configure(tiles: Dictionary, positions: Dictionary, capacity: int, animate: bool) -> void:
	cancel_pointer()
	_stop_moves()
	var previous := {}
	for key: String in _tiles:
		var tile: Button = _tiles[key]
		previous[key] = [tile.position, tile.size]
		remove_child(tile)
		tile.queue_free()
	_tiles = tiles
	_positions = positions
	_capacity = capacity
	_columns = BagPacking.columns(capacity)
	for key: String in _tiles:
		var tile: Button = _tiles[key]
		add_child(tile)
		tile.gui_input.connect(_tile_input.bind(key, tile))
		tile.pressed.connect(picked.emit.bind(key))
	_layout()
	if not _last_drop.is_empty():
		var key: String = _last_drop[0]
		if _positions.get(key) == _last_drop[1]:
			previous[key] = [_last_drop[2], _last_drop[3]]
		_last_drop.clear()
	if animate and not reduce_motion:
		for key: String in _tiles:
			if not previous.has(key): continue
			var tile: Button = _tiles[key]
			var from: Array = previous[key]
			var target := Rect2(tile.position, tile.size)
			if Rect2(from[0], from[1]) == target: continue
			tile.position = from[0]
			tile.size = from[1]
			var tween := tile.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tween.tween_property(tile, "position", target.position, 0.14)
			tween.tween_property(tile, "size", target.size, 0.14)
			_moves.append(tween)


func resize_cells(step: float) -> void:
	if is_equal_approx(_step, step): return
	cancel_pointer()
	_stop_moves()
	_step = step
	_layout()


func _stop_moves() -> void:
	for tween: Tween in _moves:
		if tween.is_valid(): tween.kill()
	_moves.clear()


func _layout() -> void:
	_rows = ceili(float(_capacity) / _columns)
	for key: String in _tiles:
		var tile: Button = _tiles[key]
		var entry: Array = _positions[key]
		var area := BagPacking.rect(int(entry[0]), BagPacking.cell_size(key, entry[1], _capacity), _columns)
		tile.position = Vector2(area.position) * _step
		tile.size = Vector2(area.size) * _step - Vector2.ONE * GAP
		_rows = maxi(_rows, area.end.y)
	custom_minimum_size = Vector2(_step * _columns, _step * _rows) - Vector2.ONE * GAP
	queue_redraw()


func _draw() -> void:
	for index in _rows * _columns:
		if index >= _capacity and index < BagPacking.RESERVE_START: continue
		var cell := BagPacking.rect(index, Vector2i.ONE, _columns)
		var area := Rect2(Vector2(cell.position) * _step, Vector2.ONE * (_step - GAP))
		var edge := UISkin.BAG_EDGE if index < _capacity else UISkin.BRASS.darkened(0.52)
		draw_rect(area, Color(UISkin.BAG_CELL, 0.66))
		draw_rect(area, edge, false, 1.0)
	if _target >= 0 and is_instance_valid(_ghost):
		var size_in_cells := BagPacking.cell_size(_key, _rotated, _capacity)
		var area := BagPacking.rect(_target, size_in_cells, _columns)
		var box := Rect2(Vector2(area.position) * _step, Vector2(area.size) * _step - Vector2.ONE * GAP)
		var color := Color("87b7a0") if _fits else UISkin.EMBER
		draw_rect(box, Color(color, 0.38))
		draw_rect(box, color, false, 2.0)


func _tile_input(event: InputEvent, key: String, tile: Button) -> void:
	var finger := NO_POINTER
	var point := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed:
		finger = event.index
		point = event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		tile.accept_event()
		if not event.pressed or event.device == InputEvent.DEVICE_ID_EMULATION: return
		finger = MOUSE_POINTER
		point = event.position
	if finger == NO_POINTER: return
	tile.accept_event()
	if _pointer != NO_POINTER: return
	scroll.stop_motion()
	_pointer = finger
	_key = key
	_press = tile.get_global_transform_with_canvas() * point
	_point = _press
	_grab = point
	_rotated = _positions[key][1]


func _input(event: InputEvent) -> void:
	if _pointer == NO_POINTER: return
	if event is InputEventScreenDrag and event.index == _pointer:
		_move_pointer(event.position)
	elif event is InputEventMouseMotion and _pointer == MOUSE_POINTER:
		_move_pointer(event.position)
	elif event is InputEventScreenTouch and event.index == _pointer and (not event.pressed or event.canceled):
		_release(event.position, event.canceled)
	elif event is InputEventScreenTouch and _pointer >= 0 and event.index != _pointer:
		get_viewport().set_input_as_handled()
		return
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and _pointer == MOUSE_POINTER:
		_release(event.position, false)
		# Let Godot clear the GUI mouse capture acquired on press.
		return
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R and is_instance_valid(_ghost):
		_rotate_drag()
	else:
		return
	get_viewport().set_input_as_handled()


func _move_pointer(point: Vector2) -> void:
	_point = point
	if not is_instance_valid(_ghost):
		if _press.distance_to(point) < DRAG_DISTANCE: return
		var tile: Button = _tiles[_key]
		_ghost = tile.duplicate(0) as Button
		_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ghost.focus_mode = Control.FOCUS_NONE
		_ghost.z_index = 4
		add_child(_ghost)
		tile.modulate.a = 0.28
		set_process(true)
	_update_drag()


func _update_drag() -> void:
	var local := get_global_transform_with_canvas().affine_inverse() * _point
	_ghost.position = local - _grab
	var xy := Vector2i(((_ghost.position + Vector2.ONE * (_step * 0.5)) / _step).floor())
	var in_scroll := Rect2(Vector2.ZERO, scroll.size).has_point(scroll.get_global_transform_with_canvas().affine_inverse() * _point)
	var in_grid := xy.x >= 0 and xy.x < _columns and xy.y >= 0 and local.y < size.y
	_target = xy.y * _columns + xy.x if in_grid and in_scroll else -1
	_fits = BagPacking.can_place(_positions, _key, _target, _rotated, _capacity)
	_ghost.modulate = Color(1, 1, 1, 0.88) if _fits else Color(1, 0.54, 0.53, 0.84)
	queue_redraw()


func _rotate_drag() -> void:
	var foot := BagPacking.cell_size(_key, _rotated, _capacity)
	if foot.x == foot.y: return
	var ratio := _grab / _ghost.size
	_rotated = not _rotated
	_ghost.size = Vector2(foot.y, foot.x) * _step - Vector2.ONE * GAP
	_grab = Vector2(1.0 - ratio.y, ratio.x) * _ghost.size
	_update_drag()


func _process(delta: float) -> void:
	# Let a finger carry a tile between the normal grid and an old-save reserve.
	var local := scroll.get_global_transform_with_canvas().affine_inverse() * _point
	var speed := clampf(local.y - (scroll.size.y - 30.0), 0.0, 30.0) - clampf(30.0 - local.y, 0.0, 30.0)
	if local.x >= 0.0 and local.x < scroll.size.x and absf(speed) > 0.0:
		var before := scroll.scroll_vertical
		scroll.scroll_vertical += roundi(speed * delta * 12.0)
		if scroll.scroll_vertical != before: _update_drag()


func _release(point: Vector2, canceled: bool) -> void:
	var key := _key
	if not is_instance_valid(_ghost):
		cancel_pointer()
		if not canceled: picked.emit(key)
		return
	_point = point
	_update_drag()
	var cell := _target
	var rotated := _rotated
	var valid := not canceled and _fits
	var ghost := _ghost
	_ghost = null
	var tile: Button = _tiles[key]
	cancel_pointer()
	if valid:
		ghost.queue_free()
		if _positions[key] != [cell, rotated]:
			_last_drop = [key, [cell, rotated], ghost.position, ghost.size]
			placed.emit(key, cell, rotated)
		else:
			picked.emit(key)
	elif reduce_motion or canceled:
		ghost.queue_free()
	else:
		var tween := ghost.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_property(ghost, "position", tile.position, 0.13)
		tween.tween_property(ghost, "size", tile.size, 0.13)
		tween.tween_property(ghost, "modulate:a", 0.0, 0.13)
		tween.chain().tween_callback(ghost.queue_free)


func cancel_pointer() -> void:
	if _tiles.has(_key): _tiles[_key].modulate.a = 1.0
	if is_instance_valid(_ghost): _ghost.queue_free()
	_ghost = null
	_key = ""
	_pointer = NO_POINTER
	_target = -1
	_fits = false
	set_process(false)
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		cancel_pointer()
