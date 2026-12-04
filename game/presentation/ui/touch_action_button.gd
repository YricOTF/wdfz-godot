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
var art: Texture2D
var _first_touch := true
var _glass: GlassSurface

func style_glass() -> void:
	clip_text=true
	tooltip_text=text
	accessibility_name=text
	expand_icon=true
	add_theme_constant_override("icon_max_width",1)
	for key: String in ["icon_normal_color","icon_hover_color","icon_pressed_color","icon_hover_pressed_color","icon_focus_color","icon_disabled_color"]:
		add_theme_color_override(key,Color.TRANSPARENT)
	custom_minimum_size=Vector2(44,44)
	for key: String in ["normal","hover","pressed","hover_pressed","disabled"]:
		add_theme_stylebox_override(key,StyleBoxEmpty.new())
	for key: String in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_disabled_color","font_focus_color"]:
		add_theme_color_override(key,Color.TRANSPARENT)
	_glass=GlassSurface.attach(self,GlassSurface.CLEAR,999.0)
	button_down.connect(func() -> void:
		_first_touch=false
		queue_redraw()
		if OS.has_feature("mobile"): Input.vibrate_handheld(18,0.35))
	button_up.connect(queue_redraw)
	toggled.connect(func(_active: bool) -> void: queue_redraw())

func set_art(texture: Texture2D) -> void:
	if texture==art: return
	art=texture
	icon=texture
	queue_redraw()

func _draw() -> void:
	if _glass==null: return
	var r:=minf(size.x,size.y)*0.5
	var center:=size*0.5
	var active:=_finger>=0 or button_pressed
	if active: draw_arc(center,r-2.5,0,TAU,48,Color(UISkin.ACCENT,0.82),5,true)
	if exhausted:
		for i in 12: draw_arc(center,r-2.0,i*TAU/12.0,(i+0.55)*TAU/12.0,4,UISkin.WARM,2.0,true)
	var label:=text.get_slice("：",0)
	var has_label:=art==null or (_first_touch and r>=24.0)
	var icon_size:=Vector2.ONE*minf(r*0.95,32.0)
	if art!=null:
		var c:=center-Vector2(0.0,4 if has_label else 0)
		draw_texture_rect(art,Rect2(c-icon_size*0.5,icon_size),false)
	if has_label:
		var font:=get_theme_font("font")
		var fs:=12 if art!=null else 17
		draw_string(font,Vector2(0,center.y+(r*0.57 if art!=null else fs*0.35)),label,HORIZONTAL_ALIGNMENT_CENTER,size.x,fs,UISkin.INK)
