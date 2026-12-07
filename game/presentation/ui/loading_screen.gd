class_name LoadingScreen
extends Control
## The oil advances at loading milestones. Only a completed entry can cover the last third.

const OIL := preload("res://game/presentation/ui/loading_oil.gdshader")
const LEVELS := [0.145, 0.36, 0.655, 1.06]
const SLIDE_SECONDS := [0.70, 0.68, 0.74, 0.94]
const SETTLE_SECONDS := 0.12
const LINE_TIME := 4.5
const LINE_FADE := 0.65
const LINES: PackedStringArray = [
	"走廊比记忆里更长一点。",
	"教室的灯还亮着。",
	"闭上眼睛，铃声就在耳边。",
	"窗外的天色停在了傍晚。",
	"黑板上的字，好像不是你写的。",
	"有人在楼梯口数台阶。",
	"值日表上多了一个名字。",
	"广播里的沙沙声，一直没有停。",
]
const EXAM_LINES: PackedStringArray = ["窗外传来操场上的哨声。", "监考老师在讲台上清点试卷。", "有人在草稿纸上试笔。"]

signal leave_requested

@export var fade_in := 0.20
@export var fade_out := 0.38

var normal_campus := false
var reduce_motion := false
var progress := 0.0
var stage := ""
var oil_level := -0.15
var _t := 0.0
var _out_t := -1.0
var _fade_from := 0.0
var _finish_requested := false
var _step_index := 0
var _slide_start := oil_level
var _slide_time := 0.0
var _settle_left := 0.0
var _line_index := 0
var _line: Label
var _footer: VBoxContainer
var _progress_panel: PanelContainer
var _stage_label: Label
var _percent: Label
var _bar: ProgressBar
var _team: BoxContainer
var _team_status: Label
var _oil: ShaderMaterial


func _init() -> void:
	name = "LoadingScreen"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	focus_mode = Control.FOCUS_ALL
	modulate.a = 0.0


func _ready() -> void:
	var surface := ColorRect.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_oil = ShaderMaterial.new()
	_oil.shader = OIL
	surface.material = _oil
	add_child(surface)

	_footer = VBoxContainer.new()
	_footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_footer.add_theme_constant_override("separation", 8)
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_footer)
	_line = Label.new()
	_line.name = "LoadingLine"
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_line.add_theme_color_override("font_color", Color("e0e0e0"))
	_line.add_theme_color_override("font_outline_color", Color("111111"))
	_line.add_theme_constant_override("outline_size", 4)
	_line_index = randi() % LINES.size()
	_footer.add_child(_line)

	_progress_panel = PanelContainer.new()
	_progress_panel.name = "LoadingProgress"
	var style := UISkin.panel(14)
	style.bg_color = Color("171014")
	style.border_color = UISkin.DANGER.darkened(0.45)
	style.border_width_top = 1
	style.border_width_bottom = 1
	_progress_panel.add_theme_stylebox_override("panel", style)
	_footer.add_child(_progress_panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 9)
	_progress_panel.add_child(stack)
	var row := HBoxContainer.new()
	stack.add_child(row)
	_stage_label = Label.new()
	_stage_label.name = "LoadingStage"
	_stage_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_stage_label)
	_percent = Label.new()
	_percent.name = "LoadingPercent"
	_percent.add_theme_color_override("font_color", UISkin.DANGER)
	_percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_percent)
	_bar = ProgressBar.new()
	_bar.name = "LoadingBar"
	_bar.custom_minimum_size.y = 4
	_bar.show_percentage = false
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = UISkin.DANGER
	_bar.add_theme_stylebox_override("fill", fill)
	stack.add_child(_bar)
	_team = BoxContainer.new()
	_team.alignment = BoxContainer.ALIGNMENT_END
	_team.add_theme_constant_override("separation", 10)
	_team_status = Label.new()
	_team_status.name = "LoadingTeamStatus"
	_team_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_team_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_team_status.add_theme_color_override("font_color", UISkin.MUTED)
	_team.add_child(_team_status)
	var leave := Button.new()
	leave.text = "离开房间"
	leave.custom_minimum_size.y = 44
	leave.pressed.connect(leave_requested.emit)
	_team.add_child(leave)
	stack.add_child(_team)
	_team.hide()

	resized.connect(_fit)
	_sync_progress()
	_fit()
	_apply()
	grab_focus.call_deferred()


func _fit() -> void:
	var margin := clampf(size.y * 0.055, 18.0, 42.0)
	var safe := UISkin.touch_safe_area(get_viewport())
	var bottom := minf(safe.end.y, size.y) - margin
	_footer.offset_left = maxf(0.0, safe.position.x) + margin
	_footer.offset_right = minf(safe.end.x - size.x, 0.0) - margin
	_footer.offset_top = bottom - size.y
	_footer.offset_bottom = bottom - size.y
	_team.vertical = size.x < 430.0
	var text_scale := get_theme_default_font_size() / 16.0
	_line.add_theme_font_size_override("font_size", roundi(clampf(size.y * 0.023, 16.0, 23.0) * text_scale))
	_oil.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))


func set_progress(amount: float, what: String = "") -> void:
	progress = clampf(maxf(progress, amount), 0.0, 1.0)
	if not what.is_empty():
		stage = what
	_sync_progress()


func _sync_progress() -> void:
	if not is_instance_valid(_bar): return
	var percent := 100 if _finish_requested else mini(99, floori(progress * 100.0))
	_stage_label.text = stage if not stage.is_empty() else "准备进入校园"
	_percent.text = "%d%%" % percent
	_bar.value = percent


func set_team(ready: int, total: int, minimum: int) -> void:
	_team_status.text = "队员就绪  %d/%d" % [ready, total] if total >= minimum else "队员不足，等待重连"
	if not _finish_requested:
		_team.show()


## The world, or the entire cooperative room, is ready to reveal.
func finish() -> void:
	if _finish_requested or closing():
		return
	_finish_requested = true
	set_progress(1.0)
	_team.hide()


func finishing() -> bool:
	return _finish_requested


## Cancellation fades the current frame and gives the menu back its input immediately.
func close() -> void:
	_start_fade()
	_finish_requested = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_team.hide()
	release_focus()


func _start_fade() -> void:
	if closing(): return
	_fade_from = modulate.a
	_out_t = 0.0


func closing() -> bool:
	return _out_t >= 0.0


func _gui_input(_event: InputEvent) -> void:
	accept_event()


func _input(event: InputEvent) -> void:
	if (closing() and not finishing()) or not (event is InputEventKey or event is InputEventJoypadButton): return
	# A panel built during the load can grab focus even when it is behind the cover.
	var focus := get_viewport().gui_get_focus_owner()
	if focus != self and (focus == null or not is_ancestor_of(focus)):
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	# A slow model build can stall a frame. Bound the visual step so the front never jumps ahead.
	var step := minf(delta, 0.05)
	_t += step
	if closing():
		_out_t += step
		if _out_t >= fade_out:
			queue_free()
			return
		modulate.a = _fade_from * (1.0 - _out_t / fade_out)
	else:
		modulate.a = minf(1.0, _t / fade_in) if fade_in > 0.0 else 1.0
		_advance_oil(step)
	_apply()


func _advance_oil(step: float) -> void:
	var wanted := 0
	if _finish_requested:
		wanted = LEVELS.size() - 1
	elif progress >= 0.68:
		wanted = 2
	elif progress >= 0.26:
		wanted = 1
	if _step_index > wanted:
		return
	if _settle_left > 0.0:
		_settle_left -= step
		return
	var duration: float = SLIDE_SECONDS[_step_index]
	if reduce_motion:
		duration *= 0.45
	_slide_time += step
	var fraction := minf(_slide_time / duration, 1.0)
	oil_level = lerpf(_slide_start, LEVELS[_step_index], smoothstep(0.0, 1.0, fraction))
	if fraction < 1.0:
		return
	_step_index += 1
	_slide_start = oil_level
	_slide_time = 0.0
	_settle_left = SETTLE_SECONDS
	if _step_index == LEVELS.size():
		_start_fade()


func _apply() -> void:
	_oil.set_shader_parameter("level", oil_level)
	_oil.set_shader_parameter("flow_time", 0.0 if reduce_motion else _t)
	var lines := EXAM_LINES if normal_campus else LINES
	var turn := 0 if reduce_motion else int(_t / LINE_TIME)
	var text := lines[(_line_index + turn) % lines.size()]
	if _line.text != text:
		_line.text = text
	if reduce_motion:
		_line.modulate.a = 1.0
		return
	var into := fposmod(_t, LINE_TIME)
	var appear := smoothstep(0.0, LINE_FADE, into) if turn > 0 else 1.0
	var disappear := 1.0 - smoothstep(LINE_TIME - LINE_FADE, LINE_TIME, into)
	var breath := 0.76 + 0.24 * cos(_t * TAU / 3.8)
	_line.modulate.a = breath * appear * disappear
