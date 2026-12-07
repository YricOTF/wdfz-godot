class_name UISkin
extends RefCounted
## Ink, aged paper and emergency red for the menus, documents and HUD.
const THEME: Theme = preload("res://content/ui/theme.tres")
const TITLE: Font = preload("res://content/fonts/menu-title.otf")
const INK := Color("f3e9d9")
const MUTED := Color("c5b9aa")
const ACCENT := Color("e9c8a9")
const WARM := Color("edba83")
const DANGER := Color("ef8d81")
const CARD := Color("21191bf2")
const CARD_EDGE := Color("69534b")
const SHADE := Color("0f0a0d")
const GLASS := Color.BLACK
static var _monochrome: ShaderMaterial
static var _stain_materials: Array[ShaderMaterial] = []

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
	label.add_theme_color_override("font_color", INK)
	label.add_theme_color_override("font_shadow_color", Color("6b2927"))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 3)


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
