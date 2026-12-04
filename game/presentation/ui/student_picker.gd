class_name StudentPicker
extends Control
## Touch and keyboard both preview a cast member before confirming a reservation.
signal picked(id: String)
signal dismissed
var selected := ""
var cards: Dictionary = {}
var confirm: Button
var studio: StudentStudio
var _studio_mount: MarginContainer
var _role: Label
var _name_label: Label
var _line: Label
var _pose: Button
var _back: Button
var _slots := {}
var _local_id := ""
var _labels := {}
var _from: WeakRef
var _scene_box: MarginContainer


func _ready() -> void:
	name = "CharacterPicker"
	theme = NightMenuTheme.shared()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	UISkin.shade(self, .97, NightMenuTheme.SHADE)
	_scene_box = MarginContainer.new()
	_scene_box.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_scene_box)
	_scene_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	_scene_box.add_child(row)
	var stage := PanelContainer.new()
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_stretch_ratio = .64
	stage.add_theme_stylebox_override("panel", NightMenuTheme.board(2))
	row.add_child(stage)
	UIArt.decorate(stage)
	var photograph := VBoxContainer.new()
	photograph.add_theme_constant_override("separation", 2)
	stage.add_child(photograph)
	_studio_mount = MarginContainer.new()
	_studio_mount.size_flags_vertical = Control.SIZE_EXPAND_FILL
	photograph.add_child(_studio_mount)
	var rotate_hint := _label(photograph, 13)
	rotate_hint.text = "拖动旋转"
	rotate_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rotate_hint.add_theme_color_override("font_color", NightMenuTheme.MUTED)
	var dossier := PanelContainer.new()
	dossier.add_theme_stylebox_override("panel", NightMenuTheme.board(16))
	dossier.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(dossier)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	dossier.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var heading := _label(header, 21)
	heading.text = "选择角色"
	heading.theme_type_variation = "HeadingLabel"
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_role = _label(header, 14)
	_role.theme_type_variation = "HudPill"
	_role.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_child(HSeparator.new())
	_name_label = _label(column, 32)
	_name_label.theme_type_variation = "HeadingLabel"
	_line = _label(column, 16)
	_line.add_theme_color_override("font_color", NightMenuTheme.MUTED)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var grid := GridContainer.new()
	grid.name = "Cast"
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(grid)
	for id: String in StudentCast.IDS:
		var card := Button.new()
		PaperSurface.paper_button(card)
		card.name = "Cast_" + id
		card.custom_minimum_size = Vector2(78,47)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.clip_contents = true
		grid.add_child(card)
		var inside := HBoxContainer.new()
		inside.mouse_filter = MOUSE_FILTER_IGNORE
		card.add_child(inside)
		inside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inside.offset_left = 8
		inside.offset_right = -6
		inside.add_theme_constant_override("separation", 5)
		var portrait := TextureRect.new()
		portrait.texture = load("res://assets/characters/%s.webp" % id)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.custom_minimum_size.x = 42
		portrait.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		portrait.mouse_filter = MOUSE_FILTER_IGNORE
		inside.add_child(portrait)
		var words := _label(inside, 16)
		words.custom_minimum_size.x = 68
		words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		words.clip_text = true
		_labels[id] = words
		card.pressed.connect(_select.bind(id))
		cards[id] = card
	var footer := HBoxContainer.new()
	GlassSurface.attach(footer)
	column.add_child(footer)
	_back = _button(footer, "返回", close)
	_pose = _button(footer, "试走", _cycle)
	confirm = _button(footer, "选用角色", _confirm)
	confirm.theme_type_variation = "PrimaryButton"
	confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resized.connect(_fit)
	theme_changed.connect(func() -> void: _fit.call_deferred())
	hide()


func open(id: String, owners: Dictionary = {}, local: String = "") -> void:
	if not visible:
		_from = weakref(get_viewport().gui_get_focus_owner())
		studio = StudentStudio.new()
		_studio_mount.add_child(studio)
	_slots = owners
	_local_id = local
	show()
	move_to_front()
	_fit()
	_select(StudentCast.resolve(id))
	(cards[selected] as Button).grab_focus()


func set_slots(owners: Dictionary) -> void:
	_slots = owners
	if visible: _paint()


func _select(id: String) -> void:
	selected = id
	studio.select_character(id)
	_pose.text = "试走"
	_paint()


func _paint() -> void:
	var data: Dictionary = StudentCast.PEOPLE[selected]
	_role.text = data["club"]
	_name_label.text = data["name"]
	_line.text = "“%s”" % data["line"]
	for id: String in cards:
		var taken := _taken(id)
		var label: Label = _labels[id]
		var status := "队友已选" if taken else "已选用" if _slots.has(id) else "预览" if id == selected else ""
		label.text = String(StudentCast.PEOPLE[id]["name"]) + ("\n" + status if status != "" else "")
		var card: Button = cards[id]
		card.accessibility_name = "%s · %s" % [StudentCast.PEOPLE[id]["name"], label.text.get_slice("\n", 1)]
		card.modulate = Color("c6c6ba") if taken else Color.WHITE
		card.theme_type_variation = "PrimaryButton" if id == selected else "CommandButton"
		label.add_theme_color_override("font_color", NightMenuTheme.INK if id == selected else NightMenuTheme.CHALK)
	confirm.disabled = _taken(selected)
	confirm.text = "已被队友选用" if confirm.disabled else "选用角色"


func _taken(id: String) -> bool:
	return _slots.has(id) and _slots[id] != _local_id


func _cycle() -> void:
	var poses := ["idle", "walk", "run", "sit"]
	var i := (poses.find(studio.action) + 1) % poses.size()
	studio.action = poses[i]
	_pose.text = ["试走", "试跑", "坐下", "起身"][i]


func _confirm() -> void:
	if not visible or _taken(selected): return
	var choice := selected
	close()
	picked.emit(choice)


func close() -> void:
	if not visible: return
	hide()
	if is_instance_valid(studio):
		_studio_mount.remove_child(studio)
		studio.queue_free()
		studio = null
	var prior := _from.get_ref() as Control if _from != null else null
	if is_instance_valid(prior) and prior.is_visible_in_tree(): prior.grab_focus()
	dismissed.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_pressed() or event.is_echo(): return
	if event.is_action("ui_cancel"):
		close()
	elif event is InputEventKey and event.physical_keycode == KEY_TAB:
		var targets := cards.values() + [_back, _pose]
		if not confirm.disabled: targets.append(confirm)
		var at := targets.find(get_viewport().gui_get_focus_owner())
		targets[wrapi(at + (-1 if event.shift_pressed else 1), 0, targets.size())].grab_focus()
	elif event is InputEventKey and event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_4:
		_select(StudentCast.IDS[event.physical_keycode-KEY_1])
		cards[selected].grab_focus()
	else: return
	get_viewport().set_input_as_handled()


func _fit() -> void:
	var margin := clampi(roundi(size.y * .045), 12, 44)
	for side in ["left","top","right","bottom"]: _scene_box.add_theme_constant_override("margin_"+side, margin)
	var text_scale := get_theme_default_font_size() / 16.0
	_name_label.add_theme_font_size_override("font_size", roundi((26 if size.y < 440 else 36) * sqrt(text_scale)))
	_line.add_theme_font_size_override("font_size", roundi(16 * sqrt(text_scale)))
	_role.add_theme_font_size_override("font_size", roundi(14 * sqrt(text_scale)))
	var card_size := roundi(16 * text_scale)
	for label: Label in _labels.values():
		label.add_theme_font_size_override("font_size", card_size)
		label.custom_minimum_size.x = ceilf(label.get_theme_font("font").get_string_size("队友已选", HORIZONTAL_ALIGNMENT_LEFT, -1, card_size).x) + 4


static func _label(parent: Control, font_size: int) -> Label:
	var label := Label.new()
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


static func _button(parent: Control, label: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size.y = 46
	button.pressed.connect(callback)
	parent.add_child(button)
	return button
