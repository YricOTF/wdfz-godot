class_name CorridorDust
extends Control
## A few specks moving through the corridor light. The photograph carries the still frame.
const MOTES := 24
const DRAW_INTERVAL := 0.125

var _time := 0.0
var _since_draw := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	visibility_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	set_process(is_visible_in_tree())
	queue_redraw()


func _process(delta: float) -> void:
	_time = fposmod(_time + delta, 1000.0)
	_since_draw += delta
	if _since_draw >= DRAW_INTERVAL:
		_since_draw = fposmod(_since_draw, DRAW_INTERVAL)
		queue_redraw()


func _draw() -> void:
	var strokes := PackedVector2Array()
	for i in MOTES:
		var y := fposmod(i * 0.38197 - _time * 0.009, 1.0)
		var x := 0.66 + 0.30 * fposmod(i * 0.61803, 1.0) + 0.009 * sin(i + _time * 0.25)
		var at := Vector2(x, y) * size
		strokes.append(at)
		strokes.append(at + Vector2(0.7, 0.45))
	draw_multiline(strokes, Color(0.88, 0.91, 0.75, 0.26), 1.0, true)
