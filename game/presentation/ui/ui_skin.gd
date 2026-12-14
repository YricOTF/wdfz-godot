class_name UISkin
extends RefCounted
## Shared grayscale controls with warm accents for selected horror screens.
const THEME: Theme = preload("res://content/ui/theme.tres")
const TITLE: Font = preload("res://content/fonts/menu-title.otf")
const INK := Color("f5f5f5")
const MUTED := Color("bbbbbb")
const ACCENT := Color.WHITE
const WARM := Color("dddddd")
const DANGER := Color.WHITE
const CARD := Color(0, 0, 0, 0.24)
const CARD_EDGE := Color(1, 1, 1, 0.24)
const SHADE := Color.BLACK
const GLASS := Color.BLACK
const EMBER := Color("ef8d81")
const PAPER := Color("f3e9d9")
const BRASS := Color("edba83")
const BAG_CELL := Color("21191bf2")
const BAG_EDGE := Color("69534b")
static var _monochrome: ShaderMaterial
static var _stain_materials: Array[ShaderMaterial] = []
static var _ember_button_styles: Dictionary = {}

static func panel(margin: int = 16) -> StyleBoxFlat:
	var style := THEME.get_stylebox("panel","PanelContainer").duplicate() as StyleBoxFlat
	style.set_content_margin_all(margin)
	return style


static func frameless(margin: int = 0) -> StyleBoxEmpty:
	var style := StyleBoxEmpty.new()
	style.set_content_margin_all(margin)
	return style


static func printed_title(label: Label) -> void:
	label.add_theme_font_override("font", TITLE)
	label.add_theme_color_override("font_color", PAPER)
	label.add_theme_color_override("font_shadow_color", Color("6b2927"))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 3)


static func ember_button(button: Button) -> void:
	button.theme_type_variation = "PrimaryButton"
	if _ember_button_styles.is_empty():
		for state: String in ["normal", "hover"]:
			var style := THEME.get_stylebox(state, "PrimaryButton").duplicate() as StyleBoxFlat
			style.bg_color = Color("4a1816dc") if state == "normal" else Color("6e211ef0")
			style.border_color = EMBER
			style.border_width_left = 3
			_ember_button_styles[state] = style
	button.add_theme_stylebox_override("normal", _ember_button_styles["normal"])
	for state: String in ["hover", "pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, _ember_button_styles["hover"])


static func bag_panel(margin: int) -> StyleBoxFlat:
	var style := panel(margin)
	style.bg_color = Color("110c0ef5")
	style.border_color = BAG_EDGE
	style.border_width_top = 1
	style.border_width_bottom = 1
	return style


static func monochrome() -> ShaderMaterial:
	if _monochrome == null:
		_monochrome = ShaderMaterial.new()
		_monochrome.shader = preload("res://content/ui/monochrome.gdshader")
	return _monochrome


## Fade the surface in place. Its focus, scroll position and input bounds stay live.
static func reveal(surface: Control, reduced: bool, duration: float = 0.22) -> void:
	if surface.has_meta(&"ui_reveal"):
		var previous := surface.get_meta(&"ui_reveal") as Tween
		if previous != null: previous.kill()
		surface.remove_meta(&"ui_reveal")
	surface.modulate.a = 1.0
	if reduced or not surface.is_visible_in_tree(): return
	surface.modulate.a = 0.58
	var tween := surface.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	surface.set_meta(&"ui_reveal", tween)
	tween.tween_property(surface, "modulate:a", 1.0, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(surface.remove_meta.bind(&"ui_reveal"))

static func card(parent: Control) -> VBoxContainer:
	var panel_box := PanelContainer.new()
	panel_box.mouse_filter = Control.MOUSE_FILTER_PASS
	panel_box.theme_type_variation = "CardPanel"
	parent.add_child(panel_box)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation",8)
	panel_box.add_child(column)
	return column


static func shade(parent: Control, opacity: float, tint: Color = SHADE) -> ColorRect:
	var backdrop := ColorRect.new()
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.color = Color(tint, opacity)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(backdrop)
	return backdrop


static func modal_shade(parent: Control, opacity: float) -> ColorRect:
	var backdrop := shade(parent, opacity)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	var material := ShaderMaterial.new()
	material.shader = preload("res://content/ui/modal_blur.gdshader")
	var update_budget := func() -> void:
		material.set_shader_parameter("economical", CampusLighting.quality <= 1)
	backdrop.visibility_changed.connect(update_budget)
	update_budget.call()
	backdrop.material = material
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	copy.show_behind_parent = true
	backdrop.add_child(copy)
	return backdrop


static func touch_safe_area(viewport: Viewport) -> Rect2:
	var view := viewport.get_visible_rect()
	if not OS.has_feature("mobile"): return view
	var transform := viewport.get_screen_transform()
	if is_zero_approx(transform.determinant()): return view
	return TouchLayout.safe_area(view.size, Rect2(DisplayServer.get_display_safe_area()), transform)


## Screen-space decoration, independent of menu panels and their scale.
static func screen_stains() -> Control:
	if _stain_materials.is_empty():
		for corner in 4:
			var material := ShaderMaterial.new()
			material.shader = preload("res://content/ui/edge_stains.gdshader")
			material.set_shader_parameter(&"corner", corner)
			_stain_materials.append(material)
	var layer := Control.new()
	layer.name = "ScreenWaterStains"
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var marks: Array[ColorRect] = []
	for material: ShaderMaterial in _stain_materials:
		var mark := ColorRect.new()
		mark.material = material
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(mark)
		marks.append(mark)
	var fit := func() -> void:
		var extent := 2.0 * minf(124.0, minf(layer.size.x, layer.size.y) * 0.24)
		for i in 4:
			var x := 0.0 if i % 2 == 0 else layer.size.x - extent
			var y := 0.0 if i < 2 else layer.size.y - extent
			marks[i].position = Vector2(x, y)
			marks[i].size = Vector2.ONE * extent
	layer.resized.connect(fit)
	fit.call()
	return layer
