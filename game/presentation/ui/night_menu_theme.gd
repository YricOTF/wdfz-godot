class_name NightMenuTheme
extends RefCounted
## Ink, paper and the red light at the classroom door. Scoped to the menus.
const TITLE: Font = preload("res://content/fonts/menu-title.otf")
const CHALK := UISkin.INK
const MUTED := UISkin.MUTED
const VERMILION := Color("cc5943")
const INK := PaperSurface.INK
const PENCIL := PaperSurface.PEN
const RED_INK := PaperSurface.RED
const PAPER := PaperSurface.PAPER
const SHADE := UISkin.SHADE
const BOARD := UISkin.GLASS
const EDGE := Color("50564a")

static var _shared: Theme


static func shared() -> Theme:
	if _shared != null: return _shared
	var skin := Theme.new()
	var row := _row(Color("1b211ccf"), Color("51564b"))
	var quiet := _row(Color.TRANSPARENT, Color("6a6c584d"))
	var hover := _row(Color("354137"), Color("939b7c"))
	var chosen := _row(Color("2d3637"), UISkin.ACCENT)
	chosen.border_width_left = 3
	var disabled := _row(Color("191d1977"), Color("383e35"))
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = UISkin.WARM
	focus.set_border_width_all(2)
	var primary := _row(UISkin.ACCENT, UISkin.ACCENT)
	primary.border_width_left = 5
	var bright := _row(Color("abebd7"), UISkin.WARM)
	bright.border_width_left = 5
	for kind: StringName in [&"CommandButton", &"PrimaryButton", &"QuietButton", &"RailButton"]:
		skin.set_type_variation(kind, &"Button")
	for kind: StringName in [&"Button", &"CheckButton", &"CheckBox", &"OptionButton"]:
		skin.set_stylebox(&"normal", kind, row)
		skin.set_stylebox(&"hover", kind, hover)
		skin.set_stylebox(&"pressed", kind, chosen)
		skin.set_stylebox(&"hover_pressed", kind, chosen)
		skin.set_stylebox(&"disabled", kind, disabled)
		skin.set_stylebox(&"focus", kind, focus)
		for state: StringName in [&"font_color", &"font_hover_color", &"font_focus_color", &"font_pressed_color", &"font_hover_pressed_color"]:
			skin.set_color(state, kind, CHALK)
		skin.set_color(&"font_disabled_color", kind, Color("989e92"))
	for kind: StringName in [&"RailButton", &"QuietButton"]:
		skin.set_stylebox(&"normal", kind, quiet)
	skin.set_stylebox(&"normal", &"PrimaryButton", primary)
	skin.set_stylebox(&"hover", &"PrimaryButton", bright)
	skin.set_stylebox(&"pressed", &"PrimaryButton", bright)
	skin.set_stylebox(&"hover_pressed", &"PrimaryButton", bright)
	for state: StringName in [&"font_color", &"font_hover_color", &"font_focus_color", &"font_pressed_color", &"font_hover_pressed_color"]:
		skin.set_color(state, &"PrimaryButton", INK)
	skin.set_color(&"font_color", &"Label", CHALK)
	skin.set_color(&"font_color", &"HeadingLabel", CHALK)
	skin.set_stylebox(&"panel", &"PanelContainer", board(14))
	skin.set_stylebox(&"panel", &"CardPanel", board(10))
	var field := board(8)
	field.bg_color = SHADE
	for kind: StringName in [&"LineEdit", &"TextEdit"]:
		skin.set_stylebox(&"normal", kind, field)
		skin.set_stylebox(&"read_only", kind, field)
		skin.set_stylebox(&"focus", kind, focus)
		skin.set_color(&"font_color", kind, CHALK)
		skin.set_color(&"caret_color", kind, CHALK)
		skin.set_color(&"selection_color", kind, Color("574c40"))
	var line := StyleBoxLine.new()
	line.color = EDGE
	skin.set_stylebox(&"separator", &"HSeparator", line)
	var rail := StyleBoxFlat.new()
	rail.bg_color = Color("30382f36")
	rail.content_margin_left = 2
	rail.content_margin_right = 2
	var thumb := rail.duplicate() as StyleBoxFlat
	thumb.bg_color = Color("7d826dd9")
	for kind: StringName in [&"VScrollBar", &"HScrollBar"]:
		skin.set_stylebox(&"scroll", kind, rail)
		for state: StringName in [&"grabber", &"grabber_highlight", &"grabber_pressed"]:
			skin.set_stylebox(state, kind, thumb)
	var stamp := _row(Color("342521"), VERMILION)
	stamp.set_border_width_all(1)
	skin.set_stylebox(&"normal", &"HudPill", stamp)
	skin.set_color(&"font_color", &"HudPill", Color("f1b89f"))
	_shared = skin
	return skin


static func _row(fill: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.border_width_bottom = 1
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	return style


static func board(margin: int) -> StyleBoxFlat:
	var style := _row(BOARD, EDGE)
	style.set_content_margin_all(margin)
	style.set_border_width_all(1)
	return style


static func paper(margin: int) -> StyleBoxFlat:
	var style := _row(PAPER, Color("9f503d"))
	style.set_content_margin_all(margin)
	style.border_width_bottom = 0
	style.border_width_top = 3
	return style


static func printed_title(label: Label) -> void:
	label.add_theme_font_override("font", TITLE)
	label.add_theme_color_override("font_color", CHALK)
	label.add_theme_color_override("font_shadow_color", Color("712c23"))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 1)
