class_name GameUI
extends CanvasLayer

const BASE_THEME: Theme = preload("res://content/ui/theme.tres")
const LANDSCAPE_CANVAS := Vector2i(960, 540)

signal new_requested
signal new_hard_requested
signal death_menu_requested
signal load_requested
signal save_requested
signal menu_requested
signal pause_requested
signal resume_requested
signal touch_move(value: Vector2)
signal touch_look(relative: Vector2)
signal touch_sprint(value: bool)
signal interact_requested
## A choice panel button (index into the labels given to show_choice).
signal choice_selected(index: int)
signal lift_close_requested
signal item_use_requested(id: String)
signal item_hot_requested(index: int, id: String)
signal item_drop_requested(id: String)
signal item_move_requested(key: String, cell: int, rotated: bool)
signal bag_sort_requested()
signal pack_drop_requested()
signal pack_store_requested(id: String)
signal torch_charge_requested
signal achievements_requested
signal archive_requested
signal archive_omen_requested(id: String)
signal death_restart_requested
signal speedrun_requested
signal terminal_command(line: String)
signal opening_finished(skipped: bool)
signal terminal_closed
signal sound_toggled(on: bool)
signal settings_requested
signal results_requested
signal records_requested
signal legacy_import_requested(text: String)
signal grade_sound(band: String)
signal fullscreen_requested
signal map_requested(id: String)
signal map_route_requested(route: String)
signal documents_closed
signal notes_requested(query: String)
signal notes_focus_requested(route: String)
signal handbook_action_requested(action: String)
signal setting_changed(key: String, value: int)
signal touch_layout_changed(layout: Dictionary)
signal binding_changed(action: String, slot: int, key: int)
signal binding_cleared(action: String, slot: int)
signal bindings_reset(action: String)
signal primary_requested(action: String)
signal manual_requested
signal torch_requested
signal hot_requested(index: int)
signal bag_closed
signal debug_requested
signal dlc_requested
signal school_tapped
signal ending_wake_requested
signal quit_requested

@onready var menu: Control = %Menu
@onready var pause_panel: Control = %PausePanel
@onready var hud: Control = %HUD
@onready var touch_controls: Control = %TouchControls
@onready var stick: TouchStick = %MovePad
@onready var look_pad: TouchLook = %LookPad

var glass := GlassBackdrop.new()
var subtitle_mode := 1
var _mode := "menu"
var _screen_stains: Control
var fullscreen_toggle_allowed := GameSettings.can_toggle_fullscreen()
var choice_panel: PanelContainer
var selection_panel: SelectionPanel
var lift_close_button: Button
var access_digits := ""
var _keypad_prompt := ""
var _choice_box: VBoxContainer
var _choice_scroll: TouchScroll
var _choice_text: Label
var _choice_cancel: Button
var _bag_drop_row: HBoxContainer
var _bag_drop_label: Label
var _bag_pending_drop := ""
var _pack_pending_drop := false
var _touch_enabled := false
var _paper_flying := false
var _paper_pad: PaperFlightPad
var _paper_read := false
var _paper_progress: ProgressBar
var _toast_seconds := 0.0


func _enter_tree() -> void:
	if OS.has_feature("ios"): configure_apple_canvas(get_window())


## iPhone and iPad keep a landscape canvas even while UIKit is delivering a
## transient window resize during launch or rotation.
static func configure_apple_canvas(window: Window) -> void:
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.content_scale_size = LANDSCAPE_CANVAS


func _ready() -> void:
	glass.name = "GlassBackdrop"
	$Root.add_child(glass)
	$Root.move_child(glass,0)
	glass.quality_changed.connect(_glass_quality_changed)
	%NewGame.pressed.connect(func() -> void: new_requested.emit())
	%LoadGame.pressed.connect(func() -> void: load_requested.emit())
	%Resume.pressed.connect(func() -> void: resume_requested.emit())
	%Save.pressed.connect(func() -> void: save_requested.emit())
	%Reload.pressed.connect(func() -> void: load_requested.emit())
	%BackToMenu.pressed.connect(func() -> void: menu_requested.emit())
	%PauseButton.pressed.connect(func() -> void: pause_requested.emit())
	%TouchInteract.pressed.connect(func() -> void: interact_requested.emit())
	%TouchSprint.button_down.connect(_start_touch_sprint)
	%TouchSprint.button_up.connect(_finish_touch_sprint)
	%TouchSprint.pressed.connect(_tap_touch_sprint)
	stick.moved.connect(func(value: Vector2) -> void: touch_move.emit(value))
	look_pad.looked.connect(func(value: Vector2) -> void: touch_look.emit(value))
	%TouchToggle.toggled.connect(set_touch_enabled)
	_build_menu_photo()
	_build_choice()
	_build_status()
	_build_bag()
	%SchoolName.pressed.connect(func() -> void: school_tapped.emit())
	_build_touch_tools()
	_build_death()
	_style_hud()
	select_hud_slot(0)
	var hard := Button.new()
	hard.name = "HardGame"
	hard.text = "梦魇 · 新游戏"
	hard.custom_minimum_size = Vector2(0, 48)
	hard.pressed.connect(func() -> void: new_hard_requested.emit())
	%NewGame.add_sibling(hard)
	var ach := Button.new()
	ach.name = "Achievements"
	ach.text = "成就"
	ach.custom_minimum_size = Vector2(0, 48)
	ach.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ach.pressed.connect(func() -> void: achievements_requested.emit())
	var sound := CheckButton.new()
	sound.name = "SoundToggle"
	sound.text = "声音"
	sound.button_pressed = true
	sound.toggled.connect(func(on: bool) -> void: sound_toggled.emit(on))
	# Collect controls before MenuScreen arranges them into their responsive groups.
	var load_row := HFlowContainer.new()
	var option_row := HFlowContainer.new()
	var load_button: Button = %LoadGame
	var touch_toggle: CheckButton = %TouchToggle
	load_button.add_sibling(load_row)
	touch_toggle.add_sibling(option_row)
	load_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_button.reparent(load_row, false)
	load_row.add_child(ach)
	var arch := Button.new()
	arch.name = "Archive"
	arch.text = "档案馆"
	arch.custom_minimum_size = Vector2(0, 48)
	arch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arch.pressed.connect(func() -> void: archive_requested.emit())
	load_row.add_child(arch)
	var run := Button.new()
	run.name = "Speedrun"
	run.text = "速通"
	run.custom_minimum_size = Vector2(0, 48)
	run.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	run.pressed.connect(func() -> void: speedrun_requested.emit())
	load_row.add_child(run)
	touch_toggle.reparent(option_row, false)
	option_row.add_child(sound)
	var extra_row := HFlowContainer.new()
	option_row.add_sibling(extra_row)
	var imp := Button.new()
	imp.name = "ImportMenu"
	imp.text = "导入旧存档"
	imp.custom_minimum_size = Vector2(0, 48)
	imp.pressed.connect(func() -> void: show_import())
	extra_row.add_child(imp)
	var recs := Button.new()
	recs.name = "RecordsMenu"
	recs.text = "通关记录"
	recs.custom_minimum_size = Vector2(0, 48)
	recs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recs.pressed.connect(func() -> void: records_requested.emit())
	extra_row.add_child(recs)
	var gear := Button.new()
	gear.name = "SettingsMenu"
	gear.text = "设置"
	gear.custom_minimum_size = Vector2(0, 48)
	gear.pressed.connect(func() -> void: settings_requested.emit())
	extra_row.add_child(gear)
	var full := Button.new()
	full.name = "FullscreenMenu"
	full.visible = fullscreen_toggle_allowed
	full.disabled = not fullscreen_toggle_allowed
	full.text = "全屏"
	full.custom_minimum_size = Vector2(0, 48)
	full.pressed.connect(func() -> void: fullscreen_requested.emit())
	extra_row.add_child(full)
	var full2 := Button.new()
	full2.name = "FullscreenPause"
	full2.visible = fullscreen_toggle_allowed
	full2.disabled = not fullscreen_toggle_allowed
	full2.text = "全屏"
	full2.custom_minimum_size = Vector2(0, 48)
	full2.pressed.connect(func() -> void: fullscreen_requested.emit())
	%Save.add_sibling(full2)
	var gear2 := Button.new()
	gear2.name = "SettingsPause"
	gear2.text = "设置"
	gear2.custom_minimum_size = Vector2(0, 48)
	gear2.pressed.connect(func() -> void: settings_requested.emit())
	%Save.add_sibling(gear2)
	for anchor: Node in [gear,gear2]:
		var dlc:=Button.new()
		dlc.name="DlcMenu"
		dlc.text="DLC 与模块"
		dlc.custom_minimum_size.y=48
		dlc.pressed.connect(func() -> void: dlc_requested.emit())
		anchor.add_sibling(dlc)
	var notes_btn := Button.new()
	notes_btn.name = "NotesPause"
	notes_btn.text = "手册"
	notes_btn.custom_minimum_size = Vector2(0, 48)
	notes_btn.pressed.connect(func() -> void: notes_requested.emit(""))
	%Save.add_sibling(notes_btn)
	var map_btn := Button.new()
	map_btn.name = "MapPause"
	map_btn.text = "地图"
	map_btn.custom_minimum_size = Vector2(0, 48)
	map_btn.pressed.connect(func() -> void: map_requested.emit(""))
	%Save.add_sibling(map_btn)
	if DebugPanel.enabled():
		for anchor: Node in [gear, gear2]:
			var dev := Button.new()
			dev.name = "DebugTools"
			dev.text = "开发工具"
			dev.custom_minimum_size.y = 44
			dev.pressed.connect(func() -> void: debug_requested.emit())
			anchor.add_sibling(dev)
	load_button.owner = self
	touch_toggle.owner = self
	menu_screen = _build_side_menu()
	pause_screen = _build_pause_screen()
	set_touch_enabled(DisplayServer.is_touchscreen_available())
	get_tree().root.size_changed.connect(_resize)
	_resize()
	set_mode("menu")


var _last_input_ms := 0


func _input(event: InputEvent) -> void:
	_handle_ending_input(event)
	if event is InputEventMouseMotion and _mode=="play": glass.camera_motion(event.relative)
	if event is InputEventScreenDrag and _mode=="play": glass.camera_motion(event.relative)
	if _mode=="play" and not event.is_echo():
		for i in 2:
			if event.is_action_pressed("hot_%d"%(i+1)): select_hud_slot(i)
	if not event is InputEventJoypadMotion:
		_last_input_ms = Time.get_ticks_msec()
	if event is InputEventScreenTouch and event.pressed and not _touch_enabled:
		set_touch_enabled(true)


func _process(delta: float) -> void:
	if is_instance_valid(ending_panel) and ending_panel.visible: _type_ending(delta)
	if _player_seconds > 0.0:
		_player_seconds -= delta
		if _player_seconds <= 0.0 or _mode != "play" or opening_on():
			_player_caption.hide()
			_player_seconds = 0.0
	if _sound_seconds > 0.0:
		_sound_seconds -= delta
		if _sound_seconds <= 0.0 or _mode != "play" or opening_on():
			_sound_caption.hide()
			_sound_seconds = 0.0
	tick_opening(delta)
	if _mode == "menu":
		var covered := loading() and loading_screen.modulate.a >= 1.0
		if menu.visible == covered: menu.visible = not covered
	if _mode=="menu" and menu.visible and is_instance_valid(menu_preview) and menu_preview.orbit and menu_preview.texture!=null:
		var preview:=menu_preview
		var span:=preview.tall*preview.texture.get_height()*preview.size.x/maxf(1.0,preview.size.y*preview.texture.get_width())
		glass.menu_pan(preview.angle,span/preview.zoom,preview.tall/preview.zoom,preview.centre)
	if _sense != null and _sense.visible:
		_sense.tick(delta)
	if _bolt_rect != null and _bolt_level > 0.0:
		_bolt_level = maxf(0.0, _bolt_level - delta * 3.0)
		_bolt_rect.color.a = _bolt_level
	if _cam_rect != null and _cam_level > 0.0:
		_cam_level = maxf(0.0, _cam_level - delta * 2.4)
		_cam_rect.color.a = _cam_level
	if _hurt_rect != null and _hurt_level > 0.0:
		_hurt_level = maxf(0.0, _hurt_level - delta * 0.5)
		_hurt_rect.color.a = _hurt_level
	if _toast_seconds > 0.0:
		_toast_seconds -= delta
		%Toast.visible = _toast_seconds > 0.0 and not %Toast.text.is_empty()     # an empty pill is a stray box
		%Toast.modulate.a = clampf(_toast_seconds / 0.6, 0.0, 1.0)


## A phone held upright: the controls are roomier sideways (mobile.js asks for landscape).
var _orient_hint: Label


func _resize() -> void:
	var window := get_tree().root
	if not OS.has_feature("ios"):
		var reference := Vector2i(480, 800) if window.size.x < window.size.y else LANDSCAPE_CANVAS
		if window.content_scale_size != reference:
			window.content_scale_size = reference
	clear_touch()
	_update_orient_hint()
	if choice_panel != null and choice_panel.visible:
		_fit_choice.call_deferred()
	_refit_touch.call_deferred()
	_fit_bag.call_deferred()
	_fit_status.call_deferred()
	_fit_toast.call_deferred()
	_fit_ending.call_deferred()
	_fit_settings.call_deferred()
	_fit_menu_scrolls.call_deferred()
	_resize_list.call_deferred()
	if is_instance_valid(notes_panel) and notes_panel.visible:
		notes_panel.dock_rect=_pause_document_rect()
		notes_panel._fit.call_deferred()
	if is_instance_valid(map_panel) and map_panel.visible:
		_map_generation += 1
		_map_center_pending = true
	_fit_map.call_deferred()
	_fit_documents.call_deferred()


var _sheet_shade: ColorRect
var _sheet_return_focus: WeakRef
var _menu_covered := false
var menu_screen: SideMenu
var pause_screen: MenuScreen


var menu_preview: MenuPreview
var cover_dust: CorridorDust
var boot_splash: BootSplash
var menu_wake: MenuWake
## Only the launched app plays the menu's entrance (like the boot animation); embedded apps in tests and
## tools open the menu at once unless they set this.
var menu_entrance := false
var reduce_motion := false
signal boot_cue(id: String)


## The main menu: the side menu (side_menu.gd) over the panned campus panorama; the pause menu keeps MenuScreen.
func _build_side_menu() -> SideMenu:
	var content: VBoxContainer = menu.get_node("Margin/Center/Content")
	menu_preview = MenuPreview.new()
	menu.add_child(menu_preview)
	# The panorama obscures the still picture as it comes into view.
	var photo := menu.get_node("MenuPhoto")
	menu.move_child(menu_preview, photo.get_index() + 1)
	cover_dust = CorridorDust.new()
	cover_dust.name = "CorridorDust"
	menu.add_child(cover_dust)
	menu.move_child(cover_dust, menu_preview.get_index() + 1)
	var scrim := SideMenu.background_scrim()
	menu.add_child(scrim)
	_screen_stains = UISkin.screen_stains()
	menu.add_child(_screen_stains)
	var side := SideMenu.new()
	menu.add_child(side)
	side.setup(content)
	side.visibility_changed.connect(func() -> void: scrim.visible = side.visible)
	_sheet_shade = UISkin.modal_shade($Root, 0.50)
	_sheet_shade.name = "MenuSheetShade"
	_sheet_shade.hide()
	menu_preview.load_failed.connect(func() -> void:
		side.set_backdrop_orbit(false)
		cover_dust.visible = not reduce_motion
		show_notice("全景读取失败，可用右下角按钮重试。"))
	side.quit_requested.connect(func() -> void: quit_requested.emit())
	side.entry_report_copied.connect(func() -> void: show_notice("入校诊断已复制。"))
	side.backdrop_requested.connect(func() -> void: setting_changed.emit("menu_orbit", int(not menu_preview.orbit)))
	menu.get_node("Margin").hide()
	menu.get_node("Margin").queue_free()
	return side


## Menu dialogs keep the underlying page visible and suspend its input.
func _add_menu_sheet(sheet: Control) -> void:
	$Root.add_child(sheet)
	sheet.visibility_changed.connect(_sync_menu_sheets)
	_sync_menu_sheets()


## Remember each covered layer independently. A third page must not overwrite
## the focus or scroll position that belongs to the first one.
func _block_layer(layer: Control, blocked: bool) -> void:
	if blocked and not layer.has_meta(&"modal_return"):
		var state := {"scrolls": []}
		var focus := get_viewport().gui_get_focus_owner()
		if focus != null and (layer == focus or layer.is_ancestor_of(focus)):
			state["focus"] = weakref(focus)
		for scroll: ScrollContainer in layer.find_children("*", "ScrollContainer", true, false):
			if not scroll.is_visible_in_tree(): continue
			if scroll is TouchScroll: scroll.stop_motion()
			state.scrolls.append([weakref(scroll), scroll.scroll_horizontal, scroll.scroll_vertical])
		layer.set_meta(&"modal_return", state)
	layer.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if blocked else Control.MOUSE_BEHAVIOR_INHERITED
	layer.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if blocked else Control.FOCUS_BEHAVIOR_INHERITED
	if blocked or not layer.has_meta(&"modal_return"): return
	var restore: Dictionary = layer.get_meta(&"modal_return")
	layer.remove_meta(&"modal_return")
	if not layer.is_visible_in_tree(): return
	if restore.has("focus"):
		var target := restore.focus.get_ref() as Control
		if is_instance_valid(target) and target.is_visible_in_tree() and (target == layer or layer.is_ancestor_of(target)):
			target.grab_focus()
	for row: Array in restore.scrolls:
		var scroll := row[0].get_ref() as ScrollContainer
		if is_instance_valid(scroll) and scroll.is_visible_in_tree():
			scroll.scroll_horizontal = row[1]
			scroll.scroll_vertical = row[2]


var _world_sheets: Array[Control] = []
var _world_shade: ColorRect
var _world_blur: ColorRect


func add_world_sheet(sheet: Control) -> void:
	if not is_instance_valid(_world_shade):
		_world_shade = UISkin.shade($Root, 0.76)
		_world_shade.mouse_filter = Control.MOUSE_FILTER_STOP
		_world_blur = UISkin.modal_shade($Root, 0.48)
		$Root.child_order_changed.connect(_sync_world_sheets.call_deferred)
	$Root.add_child(sheet)
	_world_sheets.append(sheet)
	sheet.visibility_changed.connect(_sync_world_sheets)
	sheet.tree_exited.connect(func() -> void:
		_world_sheets.erase(sheet)
		_sync_world_sheets.call_deferred())
	_sync_world_sheets()


func _sync_world_sheets() -> void:
	if not is_instance_valid(_world_shade) or not is_inside_tree(): return
	var visible_sheets: Array[Control] = []
	var top: Control
	if _mode == "play":
		for sheet: Control in _world_sheets:
			if not is_instance_valid(sheet) or not sheet.is_visible_in_tree(): continue
			visible_sheets.append(sheet)
			if top == null or sheet.get_index() > top.get_index(): top = sheet
	for sheet: Control in _world_sheets:
		if not is_instance_valid(sheet): continue
		var has_modal: bool = (sheet == bag_panel and is_instance_valid(_bag_transfer_panel)) or (sheet is PhonePanel and sheet.photo_open())
		var covered: bool = (visible_sheets.has(sheet) and sheet != top) or has_modal
		_block_layer(sheet, covered)
	_world_shade.visible = visible_sheets.size() == 1
	_world_blur.visible = visible_sheets.size() >= 2
	if top != null:
		var shade := _world_blur if _world_blur.visible else _world_shade
		var index := top.get_index() - int(shade.get_index() < top.get_index())
		if index != shade.get_index(): $Root.move_child(shade, index)


func _sync_menu_sheets() -> void:
	if not is_instance_valid(pause_screen) or not is_instance_valid(_sheet_shade) or not is_inside_tree(): return
	var sheets: Array = [choice_panel, selection_panel, ach_panel, _import_panel, records_panel, results_panel, settings_panel, _layout_editor]
	var top: Control
	if menu.visible or pause_panel.visible:
		for sheet: Variant in sheets:
			if is_instance_valid(sheet) and sheet.is_visible_in_tree() and sheet.get_parent() == $Root:
				if top == null or sheet.get_index() > top.get_index(): top = sheet
	var covered := top != null
	var focus := get_viewport().gui_get_focus_owner()
	if covered and not _menu_covered and focus != null and (menu_screen.is_ancestor_of(focus) or pause_screen.is_ancestor_of(focus)):
		_sheet_return_focus = weakref(focus)
	_menu_covered = covered
	for base: Control in [menu_screen, pause_screen]:
		_block_layer(base, covered and base.is_visible_in_tree())
	for sheet: Variant in sheets:
		if not is_instance_valid(sheet): continue
		var blocked: bool = covered and sheet != top and sheet.is_visible_in_tree()
		_block_layer(sheet, blocked)
	_sheet_shade.visible = covered
	if covered:
		var insertion := top.get_index() - int(_sheet_shade.get_index() < top.get_index())
		$Root.move_child(_sheet_shade, insertion)
	if not covered and _sheet_return_focus != null:
		var previous := _sheet_return_focus.get_ref() as Control
		_sheet_return_focus = null
		var current := get_viewport().gui_get_focus_owner()
		if is_instance_valid(previous) and previous.is_visible_in_tree() and (current == null or not current.is_visible_in_tree()):
			previous.grab_focus()


func _build_pause_screen() -> MenuScreen:
	var margin := pause_panel.get_node("Margin") as MarginContainer
	var screen := MenuScreen.new()
	pause_panel.add_child(screen)
	screen.setup(margin.get_node("Center/Content"))
	margin.hide()
	margin.queue_free()
	return screen


func set_menu_presentation(reduced: bool, orbit: bool) -> void:
	reduce_motion = reduced
	menu_screen.set_reduce_motion(reduced)
	menu_preview.still = reduced
	menu_preview.set_orbit(orbit)
	menu_screen.set_backdrop_orbit(menu_preview.orbit)
	cover_dust.visible = not reduced and not menu_preview.orbit
	if reduced and is_instance_valid(menu_wake): menu_wake.finish()
	if is_instance_valid(settings_panel): settings_panel.set_reduce_motion(reduced)
	if is_instance_valid(selection_panel): selection_panel.set_reduce_motion(reduced)
	if reduced: pause_screen.reveal(true)


## The opening animation before the menu (boot_splash.gd); the menu's panorama is loaded underneath.
func play_boot(reduce_motion: bool) -> void:
	if is_instance_valid(boot_splash):
		return
	boot_splash = BootSplash.new()
	boot_splash.reduce_motion = reduce_motion
	boot_splash.cue.connect(func(id: String) -> void: boot_cue.emit(id))
	boot_splash.finished.connect(func(_skipped: bool) -> void:
		boot_splash = null
		if menu.visible: _enter_menu())
	$Root.add_child(boot_splash)
	if is_instance_valid(menu_preview):
		menu_preview.begin_load()


## Open the main menu while the campus behind it wakes (menu_wake.gd).
func _enter_menu(wake: bool = true) -> void:
	menu_screen.enter()
	if not wake or not menu_entrance or boot_playing():
		return
	if is_instance_valid(menu_wake):
		menu_wake.queue_free()
	menu_wake = MenuWake.new()
	menu_wake.reduce_motion = reduce_motion
	menu_wake.preview = menu_preview
	menu_wake.cover = menu.get_node("MenuPhoto") as TextureRect
	menu.add_child(menu_wake)
	# Above the photo and the panorama, below the side menu.
	menu.move_child(menu_wake, menu_screen.get_index())
	menu_wake.finished.connect(func() -> void: menu_wake = null)


var loading_screen: LoadingScreen
var _loading_overlay: CanvasLayer


## The loading screen before a run (loading_screen.gd); on top of everything until it fades out.
var _crossing_veil: ColorRect
var _crossing_id := ""
var _crossing_elapsed := 0.0


## This veil only covers the scene. It never captures input, the HUD or the simulation.
func step_crossing(id: String, delta: float) -> void:
	if _mode != "play" or loading() or _cut_active or not hud.visible: id = ""
	if id != _crossing_id:
		_crossing_id = id
		_crossing_elapsed = 0.0
		if is_instance_valid(_crossing_veil): _crossing_veil.hide()
	if id.is_empty(): return
	_crossing_elapsed += minf(delta, 0.05)
	var elapsed := _crossing_elapsed - 0.14
	if elapsed <= 0.0: return
	if not is_instance_valid(_crossing_veil):
		_crossing_veil = UISkin.shade($Root, 1.0, Color.WHITE)
		_crossing_veil.name = "CrossingOil"
		$Root.move_child(_crossing_veil, hud.get_index())
		var surface := ShaderMaterial.new()
		surface.shader = LoadingScreen.OIL
		surface.set_shader_parameter("crossing", true)
		_crossing_veil.material = surface
	var oil := _crossing_veil.material as ShaderMaterial
	var view := get_viewport().get_visible_rect().size
	oil.set_shader_parameter("aspect", view.x / maxf(1.0, view.y))
	oil.set_shader_parameter("flow_time", 0.0 if reduce_motion else elapsed)
	oil.set_shader_parameter("level", 0.12 if reduce_motion else lerpf(-0.06, 0.29, 1.0 - exp(-elapsed * 2.0)))
	_crossing_veil.modulate.a = smoothstep(0.0, 0.18, elapsed) * (0.40 if reduce_motion else 0.68)
	_crossing_veil.show()


func show_loading() -> LoadingScreen:
	step_crossing("", 0.0)
	if loading() and not loading_screen.finishing():
		return loading_screen
	hide_loading()
	if not is_instance_valid(_loading_overlay):
		_loading_overlay = CanvasLayer.new()
		_loading_overlay.layer = layer + 1
		add_child(_loading_overlay)
	loading_screen = LoadingScreen.new()
	loading_screen.theme = $Root.theme
	loading_screen.reduce_motion = reduce_motion
	_loading_overlay.add_child(loading_screen)
	return loading_screen


func set_loading(amount: float) -> void:
	if is_instance_valid(loading_screen):
		loading_screen.set_progress(amount)


func finish_loading() -> void:
	if DisplayServer.get_name() == "headless":
		hide_loading()
	elif is_instance_valid(loading_screen):
		loading_screen.finish()


func hide_loading() -> void:
	if is_instance_valid(loading_screen):
		loading_screen.close()
		loading_screen = null


func loading() -> bool:
	return is_instance_valid(loading_screen) and loading_screen.is_inside_tree() \
		and (loading_screen.finishing() or not loading_screen.closing())


func menu_entering() -> bool:
	return is_instance_valid(menu_wake)


func boot_playing() -> bool:
	return is_instance_valid(boot_splash)


## The main menu with nothing to animate and nobody touching it for a moment: the app may lower the frame
## rate there (the background crawl is slow), which is most of the time a menu stays open.
func menu_idle() -> bool:
	if not menu.visible or boot_playing() or menu_entering() or loading() or not menu_screen.idle(): return false
	if Time.get_ticks_msec() - _last_input_ms < 1500: return false
	for panel: Variant in [settings_panel, ach_panel, records_panel, results_panel, _import_panel, selection_panel, choice_panel, map_panel, notes_panel]:
		if is_instance_valid(panel) and (panel as CanvasItem).visible: return false
	if is_instance_valid(_layout_editor): return false
	return true


func _fit_menu_scrolls() -> void:
	if is_instance_valid(menu_screen): menu_screen.refit()
	if is_instance_valid(pause_screen): pause_screen.refit()


func show_pause_detail(text: String) -> void:
	pause_screen.set_context(text)
	show_notice("")


func set_fullscreen(value: bool) -> void:
	for screen: Control in [menu_screen,pause_screen]:
		var button := screen.find_child("Fullscreen*",true,false) as Button
		button.text = "退出全屏" if value else "进入全屏"


func _update_orient_hint() -> void:
	var upright := get_tree().root.size.x < get_tree().root.size.y
	if _orient_hint == null:
		_orient_hint = Label.new()
		_orient_hint.name = "OrientationHint"
		_orient_hint.text = "请横屏游玩。竖屏不受维护。"
		_orient_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_orient_hint.custom_minimum_size = Vector2(320, 0)
		_orient_hint.modulate = Color(1, 1, 1, 0.6)
		_orient_hint.add_theme_font_size_override("font_size", 12)
		menu.add_child(_orient_hint)
		_orient_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_orient_hint.position.y -= 24.0
		_orient_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_orient_hint.visible = upright and _touch_enabled


## Gameplay prompt: keys 1–9 pick; Esc / cancel closes when permitted.
func _build_choice() -> void:
	choice_panel = PanelContainer.new()
	choice_panel.name = "ChoicePanel"
	choice_panel.visible = false
	choice_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	choice_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	choice_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	choice_panel.custom_minimum_size = Vector2(360, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_choice_text = Label.new()
	_choice_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_choice_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_choice_text)
	_choice_box = VBoxContainer.new()
	_choice_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_choice_scroll = TouchScroll.new()
	_choice_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_choice_scroll.add_child(_choice_box)
	box.add_child(_choice_scroll)
	_choice_cancel = Button.new()
	_choice_cancel.text = "返回 / 取消"
	_choice_cancel.custom_minimum_size.y = 48
	_choice_cancel.pressed.connect(choice_selected.emit.bind(-1))
	box.add_child(_choice_cancel)
	choice_panel.add_child(box)
	_add_menu_sheet(choice_panel)
	lift_close_button = TouchActionButton.new()
	lift_close_button.name = "LiftClose"
	lift_close_button.text = "关门 · V"
	lift_close_button.visible = false
	lift_close_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	lift_close_button.position.x -= 40
	lift_close_button.pressed.connect(func() -> void: lift_close_requested.emit())
	hud.add_child(lift_close_button)
	(lift_close_button as TouchActionButton).style_symbol("lift_close")


var _guidance: Label
var _tasks_panel: PanelContainer
var _pursuit_label: Label
var _status_pressure := -1
var _tracked_goal := ""
var _tasks_expanded := false


func show_guidance(hint: String) -> void:
	if _tracked_goal == hint: return
	_tracked_goal = hint
	_update_guidance()


func _update_guidance() -> void:
	var show_task := hud.visible and _drive_mode.is_empty() and not bag_open() and not _tracked_goal.is_empty()
	_tasks_panel.visible = show_task
	_guidance.visible = show_task
	_guidance.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if _tasks_expanded else TextServer.AUTOWRAP_OFF
	_guidance.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING if _tasks_expanded else TextServer.OVERRUN_TRIM_ELLIPSIS
	_guidance.clip_text = not _tasks_expanded
	_guidance.text = (("下一步 · " if _tasks_expanded else "追踪 · ") + _tracked_goal) if show_task else ""
	_status_card.visible = _status_line.visible or %Runtime.visible or show_task


func _toggle_tasks() -> void:
	if _mode != "play" or not hud.visible or opening_on() or loading() or choice_open() or bag_open() or notes_open() or terminal_open():
		return
	if is_instance_valid(map_panel) and map_panel.visible: return
	if is_instance_valid(settings_panel) and settings_panel.visible: return
	_tasks_expanded = not _tasks_expanded
	_update_guidance()


## Play HUD: time, location and the tracked task.
var interact_key := "E"          ## the first key bound to interact (KeyBindings), shown in the prompt


## The main menu's keyboard hint follows the key bindings.
func set_keys_hint(text: String) -> void:
	if is_instance_valid(menu_screen): menu_screen.set_keys_hint(text)
var _choice_arc: HudGlyph
var _search_arc := HudGlyph.new()
var _status_card: PanelContainer
var _hud_actions: HBoxContainer
var _patrol_radar: PatrolRadar
var _hud_hidden := false


func show_patrol_radar(offset: Variant = null) -> void:
	if offset == null:
		if is_instance_valid(_patrol_radar): _patrol_radar.hide()
		return
	if not is_instance_valid(_patrol_radar):
		_patrol_radar = PatrolRadar.new()
		_patrol_radar.name = "PatrolRadar"
		_patrol_radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_patrol_radar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_patrol_radar.offset_left = -122.0
		_patrol_radar.offset_right = -20.0
		_patrol_radar.offset_top = 78.0
		_patrol_radar.offset_bottom = 196.0
		hud.add_child(_patrol_radar)
	_patrol_radar.track(offset)
	_patrol_radar.show()


func _style_hud() -> void:
	var runtime := %Runtime as Label
	var top := runtime.get_parent() as HBoxContainer
	_status_card = PanelContainer.new()
	_status_card.name = "CampusStatus"
	_status_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_status_card.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	top.add_child(_status_card)
	top.move_child(_status_card, 0)
	_status_card.hide()
	var status := VBoxContainer.new()
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_theme_constant_override("separation", 2)
	_status_card.add_child(status)
	runtime.reparent(status, false)
	runtime.visible = not runtime.text.is_empty()
	runtime.add_theme_font_size_override("font_size", 16)
	_style_hud_text(runtime)
	_status_line.reparent(status, false)
	_pursuit_label = Label.new()
	_pursuit_label.name = "PursuitStatus"
	_pursuit_label.text = "巡查者正在追赶"
	_pursuit_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_hud_text(_pursuit_label)
	_pursuit_label.add_theme_color_override("font_color", UISkin.EMBER)
	_pursuit_label.hide()
	status.add_child(_pursuit_label)
	status.add_child(_build_task_row())
	_stamina.reparent(status, false)
	_stamina.custom_minimum_size = Vector2(0, 3)
	_stamina.mouse_filter=Control.MOUSE_FILTER_IGNORE
	get_viewport().size_changed.connect(_fit_status)
	var spacer := Control.new()
	spacer.name = "TopSpacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(spacer)
	_hud_actions = HBoxContainer.new()
	_hud_actions.name = "HudActions"
	_hud_actions.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_hud_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_hud_actions)
	var prompt := %Prompt as Label
	_style_hud_text(prompt)
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.anchor_left = 0.2
	prompt.anchor_right = 0.8
	prompt.anchor_top = 0.6
	prompt.anchor_bottom = 0.6
	prompt.offset_left = 0
	prompt.offset_right = 0
	prompt.offset_top = 0
	prompt.offset_bottom = 0
	prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt.grow_vertical = Control.GROW_DIRECTION_BOTH
	prompt.add_theme_constant_override("shadow_outline_size", 0)
	prompt.visible = false
	_build_captions()
	_fit_toast()
	var cross := hud.get_node("Crosshair") as Label
	cross.text = "·"
	cross.add_theme_font_size_override("font_size", 26)
	cross.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	cross.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	cross.add_theme_constant_override("outline_size", 3)


func _pause_document_rect() -> Rect2:
	if _mode!="pause" or not is_instance_valid(pause_screen): return Rect2()
	var view:=get_viewport().get_visible_rect().size
	if view.x < 900.0 or get_window().size.x<900: return Rect2()
	var start:=pause_screen._card.get_global_rect().end.x+24.0
	var rect:=Rect2(Vector2(start,24),Vector2(view.x-start-24.0,view.y-48))
	if rect.size.x<390.0: return Rect2()
	return rect


func _fit_status() -> void:
	var width := minf(300.0, hud.size.x * 0.30)
	_tasks_panel.custom_minimum_size.x = width
	_status_line.custom_minimum_size.x = width


func add_hud_action(button: Button) -> void:
	_hud_actions.add_child(button)
	_hud_actions.move_child(button, 0)


func _style_hud_text(label: Label) -> void:
	label.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	label.add_theme_color_override("font_color", UISkin.INK)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 5)


## Stamina only appears below full. Time and school status share one compact card.
func _build_status() -> void:
	_status_line = Label.new()
	_status_line.name = "Status"
	_status_line.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_status_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_line.add_theme_font_size_override("font_size", 13)
	_status_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_line.visible = false
	hud.add_child(_status_line)
	_style_hud_text(_status_line)
	_stamina = ProgressBar.new()
	_stamina.name = "Stamina"
	_stamina.show_percentage = false
	_stamina.custom_minimum_size = Vector2(180, 8)
	_stamina.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_stamina.position.y -= 90
	_stamina.visible = false
	hud.add_child(_stamina)


func _build_task_row() -> PanelContainer:
	_tasks_panel = PanelContainer.new()
	_tasks_panel.name = "TrackedTask"
	_tasks_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tasks_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_tasks_panel.hide()
	var backing := ColorRect.new()
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = preload("res://content/ui/task_row.gdshader")
	backing.material = material
	_tasks_panel.add_child(backing)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 4)
	_tasks_panel.add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 0)
	margin.add_child(row)
	touch_control("tasks").reparent(row, false)
	touch_control("tasks").size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_guidance = Label.new()
	_guidance.name = "Guidance"
	_guidance.clip_text = true
	_guidance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guidance.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_hud_text(_guidance)
	row.add_child(_guidance)
	_update_guidance_size()
	return _tasks_panel


func show_status(place: String, period: String, state: String, clock: String) -> void:
	_status_on = true
	_clock_text = "时间不明" if clock.strip_edges().is_empty() else clock
	_status_line.visible = true
	var line := "%s  ·  %s" % [place, period]
	if _status_line.text != line: _status_line.text = line
	var color := UISkin.WARM if state == "warn" else (UISkin.DANGER if state == "exam" else UISkin.MUTED)
	if _status_line.get_theme_color("font_color") != color:
		_status_line.add_theme_color_override("font_color", color)
	show_runtime(0)


func show_pressure(san: float, pursued: bool) -> void:
	var pressure := 2 if pursued else (1 if san <= 30.0 else 0)
	if _pursuit_label == null or pressure == _status_pressure: return
	_status_pressure = pressure
	_pursuit_label.visible = pursued
	var cross := hud.get_node("Crosshair") as Label
	var color := UISkin.EMBER if pursued else (UISkin.BRASS if pressure == 1 else UISkin.INK)
	cross.add_theme_color_override("font_color", Color(color, 0.75))


func reset_status() -> void:
	show_pressure(100.0, false)
	_status_on = false
	_location = ""
	_clock_text = ""
	%Runtime.text = ""
	%Runtime.visible = false
	_status_card.hide()
	_tracked_goal = ""
	_tasks_expanded = false
	_tasks_panel.hide()
	_guidance.hide()
	_guidance.text = ""
	if _status_line != null:
		_status_line.visible = false
		_stamina.visible = false


func show_stamina(value: float, maximum: float, out_of_breath: bool) -> void:
	_stamina.visible = value < 99.5
	_stamina.max_value = 100.0
	_stamina.value = clampf(value, 0.0, 100.0)
	_stamina.modulate.a = 0.56 if out_of_breath else 1.0


## The left pane is a spatial grid. The right pane keeps item details and actions.
var _bag_detail: VBoxContainer
var _bag_count: Label
var _bag_weight: Label
var _bag_hint: Label
var _bag_body: BoxContainer
var _bag_actions: GridContainer
var _bag_entries: Array = []
var _bag_positions: Dictionary = {}
var _bag_selected := ""
var _bag_selected_stack := 0
var _bag_capacity := InventoryModule.DEFAULT_CAPACITY
var _bag_extra_pocket := false
var _bag_title: Label
var _bag_hands: HBoxContainer
var _pack_drop: Button
var _bag_sort: Button
var _bag_confirm: Button
var _bag_group := ButtonGroup.new()


func _slot_style(bg: Color, edge: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = edge
	style.set_border_width_all(width)
	style.set_corner_radius_all(2)
	style.set_content_margin_all(6)
	return style


func _build_bag() -> void:
	bag_panel = PanelContainer.new()
	bag_panel.name = "BagPanel"
	bag_panel.visible = false
	bag_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	bag_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bag_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	bag_panel.custom_minimum_size = Vector2(440, 0)
	bag_panel.add_theme_stylebox_override("panel", UISkin.bag_panel(16))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var head := HBoxContainer.new()
	head.name = "BagHead"
	head.add_theme_constant_override("separation", 10)
	head.add_child(UIArt.view(UIArt.surface("empty_bag"), Vector2(30, 30)))
	_bag_title = Label.new()
	_bag_title.text = "背包"
	_bag_title.theme_type_variation = "HeadingLabel"
	_bag_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_bag_title)
	_bag_count = Label.new()
	_bag_count.name = "BagCount"
	_bag_count.theme_type_variation = "HudPill"
	_bag_count.add_theme_font_size_override("font_size", 14)
	head.add_child(_bag_count)
	_bag_sort = Button.new()
	_bag_sort.name = "BagSort"
	_bag_sort.text = "整理"
	_bag_sort.custom_minimum_size = Vector2(64, 44)
	_bag_sort.theme_type_variation = "QuietButton"
	_bag_sort.pressed.connect(bag_sort_requested.emit)
	head.add_child(_bag_sort)
	box.add_child(head)
	_bag_weight = Label.new()
	_bag_weight.name = "BagWeight"
	_bag_weight.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bag_weight.add_theme_font_size_override("font_size", 14)
	box.add_child(_bag_weight)
	box.add_child(HSeparator.new())
	_bag_scroll = TouchScroll.new()
	_bag_scroll.name = "BagScroll"
	_bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_bag_scroll.follow_focus = true
	_bag_scroll.custom_minimum_size.y = 300
	_bag_body = BoxContainer.new()
	_bag_body.name = "BagBody"
	_bag_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_body.add_theme_constant_override("separation", 16)
	_bag_scroll.add_child(_bag_body)
	var grid_column := VBoxContainer.new()
	grid_column.add_theme_constant_override("separation", 8)
	_bag_body.add_child(grid_column)
	_bag_hands = HBoxContainer.new()
	_bag_hands.name = "BagHands"
	_bag_hands.add_theme_constant_override("separation", 8)
	grid_column.add_child(_bag_hands)
	_bag_list = BackpackGrid.new()
	_bag_list.name = "BagSlots"
	_bag_list.mouse_filter = Control.MOUSE_FILTER_PASS
	_bag_list.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_bag_list.scroll = _bag_scroll
	_bag_list.picked.connect(_pick_bag_stack)
	_bag_list.placed.connect(_place_bag_stack)
	grid_column.add_child(_bag_list)
	var detail_panel := PanelContainer.new()
	detail_panel.name = "BagDetail"
	detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_panel.theme_type_variation = "CardPanel"
	_bag_detail = VBoxContainer.new()
	_bag_detail.add_theme_constant_override("separation", 8)
	detail_panel.add_child(_bag_detail)
	_bag_body.add_child(detail_panel)
	box.add_child(_bag_scroll)
	_bag_drop_row = HBoxContainer.new()
	_bag_drop_row.name = "BagDropConfirm"
	_bag_drop_row.add_theme_constant_override("separation", 10)
	_bag_drop_row.visible = false
	box.add_child(_bag_drop_row)
	_bag_drop_label = Label.new()
	_bag_drop_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bag_drop_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_drop_row.add_child(_bag_drop_label)
	var keep := Button.new()
	keep.text = "保留"
	keep.name = "BagKeep"
	keep.custom_minimum_size.y = 48
	keep.pressed.connect(_cancel_drop)
	_bag_drop_row.add_child(keep)
	_bag_confirm = Button.new()
	_bag_confirm.text = "确认丢弃"
	_bag_confirm.name = "BagConfirmDrop"
	_bag_confirm.custom_minimum_size.y = 48
	_bag_confirm.theme_type_variation = "DangerButton"
	_bag_confirm.add_theme_color_override("font_color", UISkin.EMBER)
	_bag_confirm.pressed.connect(func() -> void:
		var id := _bag_pending_drop
		var pack := _pack_pending_drop
		_cancel_drop()
		if pack: pack_drop_requested.emit()
		elif not id.is_empty(): item_drop_requested.emit(id))
	_bag_drop_row.add_child(_bag_confirm)
	var foot := HBoxContainer.new()
	foot.name = "BagFoot"
	foot.add_theme_constant_override("separation", 12)
	_bag_hint = Label.new()
	_bag_hint.name = "BagHint"
	_bag_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bag_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_hint.add_theme_font_size_override("font_size", 13)
	_bag_hint.add_theme_color_override("font_color", UISkin.MUTED)
	foot.add_child(_bag_hint)
	_pack_drop = Button.new()
	_pack_drop.name = "PutDownBackpack"
	_pack_drop.text = "放下书包"
	_pack_drop.custom_minimum_size.y = 44
	_pack_drop.theme_type_variation = "DangerButton"
	_pack_drop.add_theme_color_override("font_color", UISkin.EMBER)
	_pack_drop.pressed.connect(func() -> void:
		_bag_pending_drop = ""
		_pack_pending_drop = true
		_bag_confirm.text = "确认放下"
		_bag_drop_label.text = "双手里的物品会保留。书包和包内物品会留在脚边。"
		if _bag_entry("phone").get("bound", false) and BagPacking.hand_slot(int(_bag_positions.get("phone:0", [-1])[0]), _bag_capacity) < 0:
			_bag_drop_label.text += "随身手机需要一只空手。"
		_bag_drop_row.show()
		_fit_bag.call_deferred())
	foot.add_child(_pack_drop)
	var close := Button.new()
	close.name = "BagClose"
	close.text = "关闭"
	close.custom_minimum_size = Vector2(86, 44)
	close.theme_type_variation = "QuietButton"
	UIArt.button(close, UIArt.nav("close"), 20)
	close.pressed.connect(func() -> void: bag_closed.emit())
	foot.add_child(close)
	box.add_child(foot)
	bag_panel.add_child(box)
	add_world_sheet(bag_panel)
	bag_panel.minimum_size_changed.connect(func() -> void: _fit_bag.call_deferred())
	_search_ring = ProgressBar.new()
	_search_ring.name = "SearchRing"
	_search_ring.show_percentage = false
	_search_ring.custom_minimum_size = Vector2(90, 6)
	_search_ring.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_search_ring.position.y += 22
	_search_ring.max_value = 1.0
	_search_ring.visible = false
	hud.add_child(_search_ring)
	_search_ring.self_modulate.a=0.0
	_search_arc.kind=HudGlyph.RING
	_search_arc.size=Vector2(26,26)
	_search_arc.position=Vector2(32,-8)
	_search_ring.add_child(_search_arc)
	# The text line stays as a hidden record of the slots; the cards below carry key, picture and name.
	_hot_label = Label.new()
	_hot_label.name = "HotSlots"
	_hot_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_hot_label.position = Vector2(16, -40)
	_hot_label.add_theme_font_size_override("font_size", 14)
	_hot_label.visible = false
	hud.add_child(_hot_label)
	_hot_icons = HBoxContainer.new()
	_hot_icons.name = "HotItemArt"
	_hot_icons.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_hot_icons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hot_icons.offset_left = -20
	_hot_icons.offset_right = -20
	_hot_icons.offset_top = -98
	_hot_icons.offset_bottom = -20
	_hot_icons.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hot_icons.add_theme_constant_override("separation", 2)
	_hot_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_hot_icons)
	for i in 2:
		var slot := PanelContainer.new()
		slot.name = "HotSlot%d" % (i + 1)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := _slot_style(Color.TRANSPARENT, Color(UISkin.INK, 0.58), 0)
		style.set_content_margin_all(3)
		slot.add_theme_stylebox_override("panel", style)
		_hot_icons.add_child(slot)
		var body := HBoxContainer.new()
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_theme_constant_override("separation", 3)
		slot.add_child(body)
		var art := UIArt.view(null, Vector2(24, 24))
		art.name = "HotIllustration%d" % (i + 1)
		art.hide()
		body.add_child(art)
		_hot_art.append(art)
		var key := Label.new()
		key.text = str(i + 1)
		key.add_theme_font_size_override("font_size", 12)
		_style_hud_text(key)
		body.add_child(key)



func _bag_slot(e: Dictionary, stack_index: int) -> Button:
	var id := String(e["id"])
	var slot := Button.new()
	slot.name = _slot_name(id, stack_index)
	slot.toggle_mode = true
	slot.button_group = _bag_group
	slot.tooltip_text = String(e["name"])
	var key := BagPacking.stack_key(id, stack_index)
	var important := id in ["key", "roomkey", "archivekey", "broadcastkey", "broadcastfuse", "coil", "lens", "vial"] or bool(e.get("bound", false))
	var border := Color(UISkin.BRASS, 0.78) if important else UISkin.BAG_EDGE
	if int(_bag_positions[key][0]) >= BagPacking.RESERVE_START: border = UISkin.BRASS.darkened(0.28)
	slot.add_theme_stylebox_override("normal", _slot_style(UISkin.BAG_CELL, border, 1))
	slot.add_theme_stylebox_override("hover", _slot_style(UISkin.BAG_CELL.lightened(0.05), Color(UISkin.PAPER, 0.55), 1))
	slot.add_theme_stylebox_override("pressed", _slot_style(UISkin.BAG_CELL.lightened(0.08), UISkin.PAPER, 2))
	slot.add_theme_stylebox_override("hover_pressed", _slot_style(UISkin.BAG_CELL.lightened(0.1), UISkin.PAPER, 2))
	slot.button_pressed = id == _bag_selected and stack_index == _bag_selected_stack
	var art := UIArt.view(UIArt.item(id), Vector2.ZERO)
	art.name = "ItemArt_" + id
	art.tooltip_text = String(e["name"])
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.offset_left = 8
	art.offset_top = 6
	art.offset_right = -8
	art.offset_bottom = -20
	slot.add_child(art)
	var label := Label.new()
	label.name = "SlotName"
	label.text = String(e["short"]) if e.has("short") else String(e["name"])
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", UISkin.INK)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -20
	label.offset_left = 4
	label.offset_right = -4
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(label)
	var hot := BagPacking.hand_slot(int(_bag_positions[key][0]), _bag_capacity)
	if hot >= 0:
		var badge := Label.new()
		badge.name = "SlotHot"
		badge.text = str(hot + 1)
		badge.theme_type_variation = "HudPill"
		badge.add_theme_font_size_override("font_size", 11)
		var cap := BASE_THEME.get_stylebox("normal", "HudPill").duplicate() as StyleBoxFlat
		cap.set_content_margin_all(1)
		cap.content_margin_left = 6
		cap.content_margin_right = 6
		cap.set_corner_radius_all(5)
		cap.border_color = UISkin.WARM
		badge.add_theme_stylebox_override("normal", cap)
		badge.add_theme_color_override("font_color", UISkin.WARM)
		badge.position = Vector2(4, 4)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(badge)
	slot.focus_entered.connect(func() -> void:
		if _bag_selected != id or _bag_selected_stack != stack_index: select_bag_item(id, stack_index))
	return slot


func _slot_name(id: String, stack_index: int) -> String:
	return "Slot_" + id + ("_%d" % stack_index if stack_index > 0 else "")


func _slot_size() -> float:
	var screen := get_viewport().get_visible_rect().size
	var height_ratio := .09 if _bag_capacity >= BagPacking.LARGE_CAPACITY else .11
	return clampf((screen.x - 48.0) / BagPacking.columns(_bag_capacity), 44.0, 70.0) if screen.x < 760 else clampf(screen.y * height_ratio, 44.0, 70.0)


func _pick_bag_stack(key: String) -> void:
	select_bag_item(BagPacking.item_id(key), int(key.get_slice(":", 1)))


func _place_bag_stack(key: String, cell: int, rotated: bool) -> void:
	if _bag_positions.get(key) == [cell, rotated]: return
	_pick_bag_stack(key)
	item_move_requested.emit(key, cell, rotated)


func _rotate_bag_stack() -> void:
	var key := BagPacking.stack_key(_bag_selected, _bag_selected_stack)
	var entry: Array = _bag_positions.get(key, [])
	if entry.is_empty(): return
	var width := BagPacking.columns(_bag_capacity)
	var foot := BagPacking.cell_size(key, entry[1], _bag_capacity)
	if foot.x == foot.y: return
	var rotated := not bool(entry[1])
	var area := BagPacking.rect(int(entry[0]), foot, width)
	# Prefer the current corner, then the nearest candidate that touches the original tile.
	var turned := BagPacking.footprint(_bag_selected, rotated)
	var best_cell := -1
	var best_distance := width * 2
	for dy in range(1 - turned.y, foot.y):
		for dx in range(1 - turned.x, foot.x):
			var corner := area.position + Vector2i(dx, dy)
			var distance := absi(dx) + absi(dy)
			if corner.x < 0 or corner.x >= width or corner.y < 0 or distance >= best_distance: continue
			var cell := corner.y * width + corner.x
			if BagPacking.can_place(_bag_positions, key, cell, rotated, _bag_capacity):
				best_cell = cell
				best_distance = distance
	if best_cell >= 0:
		_place_bag_stack(key, best_cell, rotated)
	else:
		show_bag_notice("周围没有旋转空间。")


## Entries hold item details. Positions are supplied by the player inventory or packed for previews.
func show_bag(entries: Array, capacity: int = -1, positions: Dictionary = {}, kind: String = InventoryModule.STANDARD_PACK,
		extra_pocket: bool = false) -> void:
	glass.set_overlay(true)
	var next_capacity := capacity if capacity > 0 else _bag_capacity
	var hands := next_capacity == BagPacking.HANDS
	var was_hands := _bag_capacity == BagPacking.HANDS
	if positions.is_empty() and not entries.is_empty():
		var keys: Array[String] = []
		for entry: Dictionary in entries:
			for index in int(entry.get("count", 1)):
				keys.append(BagPacking.stack_key(entry["id"], index))
		positions = BagPacking.pack(keys, next_capacity, {}, extra_pocket)
	if bag_open() and entries == _bag_entries and next_capacity == _bag_capacity and positions == _bag_positions and extra_pocket == _bag_extra_pocket: return
	if hands and _pack_pending_drop: _cancel_drop()
	if not _bag_pending_drop.is_empty():
		var previous := _bag_entry(_bag_pending_drop)
		var matching := entries.any(func(e: Dictionary) -> bool:
			return e["id"] == _bag_pending_drop and not e.get("bound", false) \
				and e.get("count", 1) == previous.get("count", 1) \
				and e.get("uid") == previous.get("uid") and e.get("unit_uids") == previous.get("unit_uids"))
		if not matching: _cancel_drop()
	var had_reserve := _bag_positions.values().any(func(position: Array) -> bool: return int(position[0]) >= BagPacking.RESERVE_START)
	_bag_entries = entries.duplicate(true)
	_bag_positions = positions.duplicate(true)
	_bag_capacity = next_capacity
	_bag_extra_pocket = extra_pocket
	_bag_title.text = "双手" if hands else ("大号书包" if kind == InventoryModule.LARGE_PACK else "书包")
	_bag_sort.visible = not hands
	_pack_drop.visible = not hands
	if _bag_entry(_bag_selected).is_empty():
		_bag_selected = String(entries[0]["id"]) if not entries.is_empty() else ""
		_bag_selected_stack = 0
	if not _bag_positions.has(BagPacking.stack_key(_bag_selected, _bag_selected_stack)):
		_bag_selected_stack = 0
	_bag_scroll.stop_motion()
	_bag_group = ButtonGroup.new()
	var tiles := {}
	var grid_positions := {}
	var held_tiles := {}
	var pocket_tile: Button
	var used_cells := 0
	var reserve := false
	var held_weight := 0
	var pack_weight := 0 if hands else BagPacking.weight(kind)
	for key: String in _bag_positions:
		var id := BagPacking.item_id(key)
		var entry := _bag_entry(id)
		if entry.is_empty(): continue
		var slot := BagPacking.hand_slot(int(_bag_positions[key][0]), _bag_capacity)
		var cell := int(_bag_positions[key][0])
		var button := _bag_slot(entry, int(key.get_slice(":", 1)))
		if slot >= 0:
			held_weight += BagPacking.weight(id)
			if not hands:
				button.pressed.connect(_pick_bag_stack.bind(key))
				held_tiles[slot] = button
				continue
		else:
			pack_weight += BagPacking.weight(id)
		if cell == BagPacking.POCKET_CELL:
			button.pressed.connect(_pick_bag_stack.bind(key))
			pocket_tile = button
			continue
		if cell < _bag_capacity:
			var cell_size := BagPacking.cell_size(key, false, _bag_capacity)
			used_cells += cell_size.x * cell_size.y
		reserve = reserve or cell >= BagPacking.RESERVE_START
		tiles[key] = button
		grid_positions[key] = _bag_positions[key]
	var was_open := bag_open()
	_refresh_bag_hands(held_tiles, pocket_tile)
	_bag_list.reduce_motion = reduce_motion
	_bag_list.configure(tiles, grid_positions, next_capacity, was_open)
	_bag_count.text = "%d / %d" % [used_cells, _bag_capacity]
	_bag_count.add_theme_color_override("font_color", UISkin.WARM if used_cells >= _bag_capacity else UISkin.INK)
	_bag_weight.text = "双手 %s kg" % String.num(held_weight / 1000.0, 3)
	if not hands: _bag_weight.text = "书包 %s kg · " % String.num(pack_weight / 1000.0, 3) + _bag_weight.text
	if held_weight > 0: _bag_weight.text += " · 持物减速"
	_bag_weight.add_theme_color_override("font_color", UISkin.INK)
	if pack_weight + held_weight > BagPacking.HEAVY_WEIGHT:
		_bag_weight.text += " · 重载减速、恢复变慢"
		_bag_weight.add_theme_color_override("font_color", UISkin.WARM)
	_show_bag_detail()
	bag_panel.visible = true
	_caption_stack.hide()
	%Toast.hide()
	_refresh_play_controls()
	_fit_bag()
	_fit_bag.call_deferred()
	if reserve:
		_bag_hint.text = "下方是旧存档暂存区，可把物品拖回背包。"
	elif not was_open or had_reserve or hands != was_hands:
		_bag_hint.text = "每只手可拿一件物品。" if hands else "放下书包时保留双手持物。"
	if not was_open:
		_bag_scroll.scroll_vertical = 0
	if not was_open and not _touch_enabled:
		_focus_bag_slot.call_deferred(_bag_selected)


func _focus_bag_slot(id: String) -> void:
	if not bag_open() or _bag_selected != id or not _bag_pending_drop.is_empty(): return
	var slot := bag_panel.find_child(_slot_name(id, _bag_selected_stack), true, false) as Button
	if slot != null: slot.grab_focus()


func _refresh_bag_hands(held_tiles: Dictionary, pocket_tile: Button) -> void:
	for child in _bag_hands.get_children():
		_bag_hands.remove_child(child)
		child.queue_free()
	_bag_hands.visible = _bag_capacity != BagPacking.HANDS
	if not _bag_hands.visible: return
	var labels := ["左手", "右手"]
	if _bag_extra_pocket: labels.append("随身格")
	for index in labels.size():
		var column := VBoxContainer.new()
		if index == BagPacking.HANDS: column.name = "BagPocket"
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_bag_hands.add_child(column)
		var title := Label.new()
		title.text = labels[index]
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_color_override("font_color", UISkin.MUTED)
		column.add_child(title)
		var button: Button = pocket_tile if index == BagPacking.HANDS else held_tiles.get(index)
		if button == null:
			button = Button.new()
			button.theme_type_variation = "QuietButton"
			button.text = "空"
			button.disabled = true
		button.custom_minimum_size = Vector2(52, 48)
		column.add_child(button)


func select_bag_item(id: String, stack_index: int = 0) -> void:
	if id == _bag_selected and stack_index == _bag_selected_stack: return
	_cancel_drop()
	_bag_selected = id
	_bag_selected_stack = stack_index
	for child in _bag_list.get_children():
		if child is Button:
			(child as Button).set_pressed_no_signal(child.name == _slot_name(id, stack_index))
	for child: Button in _bag_hands.find_children("Slot_*", "Button", true, false):
		child.set_pressed_no_signal(child.name == _slot_name(id, stack_index))
	_show_bag_detail()


func bag_selected_unit() -> int:
	return _bag_selected_stack


func bag_selected() -> String:
	return _bag_selected


func _bag_entry(id: String) -> Dictionary:
	for entry: Dictionary in _bag_entries:
		if entry["id"] == id: return entry
	return {}


func _show_bag_detail() -> void:
	for child in _bag_detail.get_children():
		_bag_detail.remove_child(child)
		child.queue_free()
	_bag_actions = null
	var entry := _bag_entry(_bag_selected)
	if entry.is_empty():
		_bag_detail.add_child(UIArt.view(UIArt.surface("empty_bag"), Vector2(0, 120)))
		var empty := Label.new()
		empty.name = "BagEmpty"
		empty.text = "双手是空的。" if _bag_capacity == BagPacking.HANDS else "书包是空的。"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", UISkin.MUTED)
		_bag_detail.add_child(empty)
		return
	var id := String(entry["id"])
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	_bag_detail.add_child(top)
	var art := UIArt.view(UIArt.item(id), Vector2(96, 96))
	art.name = "BagDetailArt"
	top.add_child(art)
	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.alignment = BoxContainer.ALIGNMENT_CENTER
	copy.add_theme_constant_override("separation", 6)
	top.add_child(copy)
	var name_label := Label.new()
	name_label.name = "BagDetailName"
	name_label.text = String(entry["name"])
	name_label.theme_type_variation = "HeadingLabel"
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.custom_minimum_size.x = 140
	name_label.add_theme_color_override("font_color", UISkin.ACCENT)
	copy.add_child(name_label)
	var stack := BagPacking.stack_key(id, _bag_selected_stack)
	var position: Array = _bag_positions.get(stack, [0, false])
	var hot := BagPacking.hand_slot(int(position[0]), _bag_capacity)
	var in_pocket := int(position[0]) == BagPacking.POCKET_CELL
	var tag := Label.new()
	tag.name = "BagDetailTag"
	var size_in_cells := BagPacking.cell_size(stack, position[1], _bag_capacity)
	if hot >= 0:
		var side := "左手" if hot == 0 else "右手"
		tag.text = "%s · %d g" % [side, BagPacking.weight(id)]
		if not _touch_enabled: tag.text += " · 按 %d 使用" % (hot + 1)
	elif in_pocket:
		tag.text = "随身格 · %d g" % BagPacking.weight(id)
	else:
		tag.text = "%d×%d 格 · %d g" % [size_in_cells.x, size_in_cells.y, BagPacking.weight(id)]
	tag.add_theme_font_size_override("font_size", 13)
	tag.add_theme_color_override("font_color", UISkin.WARM if hot >= 0 else UISkin.MUTED)
	copy.add_child(tag)
	var desc := Label.new()
	desc.name = "BagDetailText"
	desc.text = String(entry["text"])
	if bool(entry.get("bound", false)):
		desc.text += "\n科技党随身物品"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A known wrap width from the first layout pass: an autowrapped label at width 0 asks for one line per glyph.
	desc.custom_minimum_size.x = 260
	desc.add_theme_color_override("font_color", UISkin.INK.darkened(0.12))
	_bag_actions = GridContainer.new()
	_bag_actions.name = "BagActions"
	_bag_actions.add_theme_constant_override("h_separation", 8)
	_bag_actions.add_theme_constant_override("v_separation", 8)
	_bag_detail.add_child(_bag_actions)
	_bag_detail.add_child(desc)
	var actions := [["使用", -1], ["左手", 0], ["右手", 1], ["丢弃", -2]]
	if hot >= 0 and _bag_capacity != BagPacking.HANDS: actions.append(["放回书包", -3])
	for spec: Array in actions:
		if spec[1] == -2 and bool(entry.get("bound", false)): continue
		var b := Button.new()
		if spec[1]==-2: b.add_theme_color_override("font_color", UISkin.EMBER)
		b.text = spec[0]
		b.custom_minimum_size = Vector2(84, 48)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.name = "Drop_" + id if spec[1] == -2 else "Item_%s_%d" % [id, int(spec[1])]
		if spec[1] == -1:
			UISkin.ember_button(b)
			b.custom_minimum_size.x = 100
			b.pressed.connect(item_use_requested.emit.bind(id))
		elif spec[1] == -3:
			b.name = "BagStowHand"
			b.pressed.connect(item_hot_requested.emit.bind(hot, ""))
		elif spec[1] == -2:
			b.theme_type_variation = "DangerButton"
			b.tooltip_text = "放在脚边的地上，之后可以捡回来"
			var shown := String(entry["short"]) if entry.has("short") else String(entry["name"])
			b.pressed.connect(func() -> void:
				_pack_pending_drop = false
				_bag_pending_drop = id
				_bag_confirm.text = "确认丢弃"
				_bag_drop_label.text = "丢弃「%s」？它会留在脚边的地上。" % shown
				_bag_drop_row.show()
				_fit_bag.call_deferred())
		else:
			var slot_index := int(spec[1])
			if hot == slot_index:
				b.text = "✓ " + b.text
				b.tooltip_text = "已拿在这只手里"
			else:
				b.tooltip_text = "拿在手里"
			b.pressed.connect(item_hot_requested.emit.bind(slot_index, id))
		_bag_actions.add_child(b)
	if in_pocket or BagPacking.can_place(_bag_positions, stack, BagPacking.POCKET_CELL, false, _bag_capacity, _bag_extra_pocket):
		var pocket := Button.new()
		pocket.name = "BagPocketMove"
		pocket.text = "放回书包" if in_pocket else "放入随身格"
		pocket.custom_minimum_size = Vector2(84, 48)
		pocket.theme_type_variation = "QuietButton"
		pocket.pressed.connect(func() -> void:
			if not in_pocket:
				_place_bag_stack(stack, BagPacking.POCKET_CELL, false)
				return
			var free := BagPacking.find_space(_bag_positions, stack, _bag_capacity)
			if free.is_empty(): show_bag_notice("我：书包里没有空格。")
			else: _place_bag_stack(stack, free[0], free[1]))
		_bag_actions.add_child(pocket)
	if hot < 0 and _bag_capacity != BagPacking.HANDS and not bool(entry.get("bound", false)):
		var transfer := Button.new()
		transfer.name = "BagTransfer"
		transfer.text = "转移"
		transfer.custom_minimum_size = Vector2(84, 48)
		transfer.pressed.connect(pack_store_requested.emit.bind(id))
		_bag_actions.add_child(transfer)
	if id == "torch":
		var charge := Button.new()
		charge.text = "用手机补电"
		charge.custom_minimum_size = Vector2(100, 48)
		charge.pressed.connect(torch_charge_requested.emit)
		_bag_actions.add_child(charge)
	if hot < 0 and size_in_cells.x != size_in_cells.y:
		var rotate := Button.new()
		rotate.name = "BagRotate"
		rotate.text = "旋转"
		rotate.custom_minimum_size = Vector2(84, 48)
		rotate.theme_type_variation = "QuietButton"
		rotate.pressed.connect(_rotate_bag_stack)
		_bag_actions.add_child(rotate)
	_fit_bag()


func _fit_bag() -> void:
	if bag_panel == null or not bag_panel.visible:
		return
	_bag_list.resize_cells(_slot_size())
	var screen := get_viewport().get_visible_rect().size
	_bag_body.vertical = screen.x < 760
	if is_instance_valid(_bag_actions):
		_bag_actions.columns = 2 if screen.x < 760 or _bag_detail.get_theme_default_font_size() > 18 else 3
	var grid_size := _bag_list.custom_minimum_size
	var body_height := grid_size.y + (_bag_hands.get_combined_minimum_size().y + 8.0 if _bag_hands.visible else 0.0)
	if _bag_body.vertical:
		body_height += _bag_detail.get_parent().get_combined_minimum_size().y + 16
	PanelLayout.fit(bag_panel, _bag_scroll, grid_size.x + 540.0, maxf(body_height, 260.0))

func show_bag_notice(text: String) -> void:
	if bag_open(): _bag_hint.text = text
	show_notice(text)


func hide_bag() -> void:
	glass.set_overlay(false)
	_close_bag_transfer()
	_cancel_drop()
	bag_panel.visible = false
	_caption_stack.show()
	_refresh_play_controls()


var _bag_transfer_panel: ColorRect


func choose_bag_target(labels: Array[String], selected: Callable) -> void:
	_close_bag_transfer()
	var page := UISkin.modal_shade($Root, 0.42)
	_bag_transfer_panel = page
	_block_layer(bag_panel, true)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UISkin.bag_panel(16))
	page.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 44
	box.offset_right = -44
	box.offset_top = 26
	box.offset_bottom = -26
	var column := VBoxContainer.new()
	box.add_child(column)
	var title := Label.new()
	title.text = "转移到哪只书包？"
	title.theme_type_variation = "HeadingLabel"
	column.add_child(title)
	var scroll := TouchScroll.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var buttons := VBoxContainer.new()
	buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(buttons)
	for i in labels.size():
		var target := Button.new()
		target.text = labels[i]
		target.custom_minimum_size.y = 48
		target.pressed.connect(func() -> void:
			_close_bag_transfer()
			selected.call(i))
		buttons.add_child(target)
	var cancel := Button.new()
	cancel.text = "返回书包"
	cancel.custom_minimum_size.y = 44
	cancel.pressed.connect(_close_bag_transfer)
	column.add_child(cancel)
	cancel.grab_focus()


func _close_bag_transfer() -> void:
	if not is_instance_valid(_bag_transfer_panel): return
	_bag_transfer_panel.hide()
	_bag_transfer_panel.queue_free()
	_bag_transfer_panel = null
	_block_layer(bag_panel, false)
	var transfer := bag_panel.find_child("BagTransfer", true, false) as Button
	if is_instance_valid(transfer) and transfer.is_visible_in_tree(): transfer.grab_focus()


func _cancel_drop() -> void:
	_bag_pending_drop = ""
	_pack_pending_drop = false
	if is_instance_valid(_bag_drop_row):
		_bag_drop_row.hide()
		_fit_bag.call_deferred()


func bag_open() -> bool:
	return bag_panel != null and bag_panel.visible


func show_search(progress: float) -> void:
	_search_ring.visible = progress > 0.0
	_search_ring.value = progress
	_search_arc.progress(clampf(progress,0.0,1.0))


## Empty shortcuts draw only the key number.
func select_hud_slot(index: int) -> void:
	if not is_instance_valid(_hot_icons): return
	for i in _hot_icons.get_child_count():
		var slot:=_hot_icons.get_child(i) as PanelContainer
		var edge:=slot.get_theme_stylebox("panel") as StyleBoxFlat
		edge.border_width_bottom = int(i == index and _hot_art[i].visible)
		slot.queue_redraw()
		var button := _touch_buttons.get("hot%d" % (i + 1)) as TouchActionButton
		if button != null:
			button.slot_selected = i == index
			button.queue_redraw()


var _cached_hot_ids: Array = []
var _cached_hot_names: Array = []


func show_hot(text: String, ids: Array = [], names: Array = []) -> void:
	if text == _hot_label.text and ids == _cached_hot_ids and names == _cached_hot_names: return
	_cached_hot_ids = ids.duplicate()
	_cached_hot_names = names.duplicate()
	_hot_label.text = text
	for i in 2:
		var id := String(ids[i]) if i < ids.size() and ids[i] != null else ""
		var texture := UIArt.item(id)
		if _hot_art[i].texture != texture:
			_hot_art[i].texture = texture
		_hot_art[i].visible = texture != null
		var shown := String(names[i]) if i < names.size() and id != "" else id
		var slot := _hot_icons.get_child(i) as PanelContainer
		var button := _touch_buttons["hot%d" % (i + 1)] as TouchActionButton
		(slot.get_theme_stylebox("panel") as StyleBoxFlat).border_width_bottom = int(_hot_art[i].visible and button.slot_selected)
		slot.queue_redraw()
		button.show_slot_item(texture, shown if not id.is_empty() else "")


## Death: a dark red fade while the (not yet ported) death scene would play, then the record
## card with message, epitaph, cause and repeated-death hints (old #die panel).
var _death_fade: ColorRect
var _death_mask_style := 0
var death_panel: PanelContainer
var _death_text: Label
var _death_art: TextureRect
var _death_layout: BoxContainer
var _death_words: VBoxContainer
var _death_actions: HFlowContainer
var _death_badge: Label
var _death_title: Label
var _death_epitaph: Label
var _death_review: Label
var _death_score: Label
var _death_restart: Button
var _death_reveal: Tween
var _death_slide: Tween


func _build_death() -> void:
	_death_fade = ColorRect.new()
	_death_fade.name = "DeathFade"
	_death_fade.color = Color(1, 1, 1, 1)
	if DisplayServer.get_name() != "headless": _death_fade.material = _death_material()
	_death_fade.visible = false
	_death_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$Root.add_child(_death_fade)
	death_panel = PanelContainer.new()
	death_panel.name = "DeathPanel"
	death_panel.visible = false
	death_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	death_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	death_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	death_panel.minimum_size_changed.connect(func() -> void: _fit_documents.call_deferred())
	var box := VBoxContainer.new()
	_death_scroll = TouchScroll.new()
	_death_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_death_scroll.follow_focus = true
	_death_layout = BoxContainer.new()
	_death_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_death_layout.add_theme_constant_override("separation",20)
	_death_art = UIArt.view(null,Vector2(210,155))
	_death_art.name = "DeathIllustration"
	_death_art.material = _memory_surface(0,.06,false)
	_death_art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_death_layout.add_child(_death_art)
	_death_words = VBoxContainer.new()
	_death_words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_death_words.size_flags_stretch_ratio = 1.55
	_death_words.add_theme_constant_override("separation",11)
	_death_layout.add_child(_death_words)
	var heading := HBoxContainer.new()
	_death_words.add_child(heading)
	_death_title = _card_label(heading)
	_death_title.add_theme_font_size_override("font_size",28)
	_death_badge = _card_label(heading)
	_death_badge.text = "新档案"
	_death_badge.add_theme_color_override("font_color",UISkin.ACCENT)
	_death_epitaph = _card_label(_death_words)
	_death_text = _card_label(_death_words)
	_death_review = _card_label(_death_words)
	_death_score = _card_label(_death_words)
	_death_scroll.add_child(_death_layout)
	box.add_child(_death_scroll)
	_death_actions = HFlowContainer.new()
	_death_actions.add_theme_constant_override("h_separation",10)
	box.add_child(_death_actions)
	_death_restart = Button.new()
	_death_restart.name = "DeathRestart"
	_death_restart.text = "再睁开眼"
	_death_restart.custom_minimum_size = Vector2(128,48)
	_death_restart.pressed.connect(func() -> void: death_restart_requested.emit())
	_death_actions.add_child(_death_restart)
	var back := Button.new()
	back.name = "DeathMenu"
	back.text = "回到菜单"
	back.custom_minimum_size = Vector2(128,48)
	back.pressed.connect(func() -> void: death_menu_requested.emit())
	_death_actions.add_child(back)
	death_panel.add_child(box)
	_death_restart.theme_type_variation = &"PrimaryButton"
	$Root.add_child(death_panel)


## Screen-space overlay accompanying the world death scene: the style follows the family of the
## cause. 0 closing vignette, 1 rising water, 2 flickering specks, 3 falling streaks, 4 hands from the sides.
const DEATH_STYLE := {"drown": [1, Color(0.04, 0.12, 0.15)], "water": [1, Color(0.05, 0.1, 0.16)], "freeze": [1, Color(0.55, 0.7, 0.78)],
	"swarm": [2, Color(0.06, 0.05, 0.03)], "shatter": [2, Color(0.75, 0.8, 0.85)], "floor": [3, Color(0.03, 0.03, 0.04)],
	"deep": [3, Color(0.02, 0.02, 0.03)], "slit": [3, Color(0.0, 0.0, 0.0)], "squeeze": [3, Color(0.04, 0.04, 0.04)],
	"campus_fall": [3, Color(0.03, 0.03, 0.04)], "grip": [4, Color(0.04, 0.0, 0.0)], "hand": [4, Color(0.05, 0.02, 0.02)],
	"liftdoor": [4, Color(0.03, 0.03, 0.04)], "follow": [4, Color(0.06, 0.06, 0.07)], "neck": [4, Color(0.03, 0.0, 0.0)],
	"trash": [4, Color(0.0, 0.0, 0.0)], "ring": [0, Color(0.1, 0.1, 0.09)], "names": [0, Color(0.1, 0.02, 0.02)]}


static func death_style(fx: String) -> Array:
	return DEATH_STYLE.get(fx, [0, Color(0.1, 0.0, 0.0)])


func _death_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.1, 0.0, 0.0, 1.0);
uniform float progress = 0.0;
uniform int style = 0;
uniform bool gentle = false;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 uv = UV;
	float p = clamp(progress,0.0,1.0);
	float side = 2.0 * min(uv.x,1.0-uv.x);
	float lid = 2.0 * min(uv.y,1.0-uv.y);
	float r = length(uv-0.5)*1.4142;
	float a = 0.0;
	vec3 ink = tint.rgb;
	if (style == 0) {
		a = smoothstep(.96-p,1.18-p,r);
	} else if (style == 1) {
		float ripple = sin(uv.x*26.0 + p*8.0)*.013 + sin(uv.x*7.0-p*4.0)*.012;
		float water = uv.y - (1.04-p*1.10 + ripple);
		a = smoothstep(-.018,.038,water);
		ink += vec3(.10,.16,.17) * (1.0-smoothstep(.0,.032,abs(water)));
	} else if (style == 2) {
		float grain = h(floor(uv*vec2(140.,82.)));
		a = smoothstep(grain*.76,grain*.76+.25,p);
	} else if (style == 3) {
		float line = h(vec2(floor(uv.x*90.),0.));
		a = smoothstep(.85-p,1.2-p,uv.y*.64+line*.36);
	} else if (style == 4 || style == 8) {
		float seam = (style == 8 ? sin(uv.y*10.)*.009 : sin(uv.y*4.)*.07)*(1.0-p);
		a = 1.0-smoothstep(p-.07,p+.02,side+seam);
	} else if (style == 5) {
		a = 1.0-smoothstep(p-.10,p+.025,lid-(uv.x-.5)*(uv.x-.5)*.55*(1.0-p));
	} else if (style == 6) {
		float dust = h(floor(uv*vec2(180.,92.)))*.065;
		a = 1.0-smoothstep(p-.10,p+.025,uv.x*.92+dust);
	} else if (style == 7) {
		a = 1.0-smoothstep(p-.06,p+.01,uv.y*.98+uv.x*.018);
	} else if (style == 9) {
		float fold = abs(uv.x-.50)*1.6 + abs(uv.y-.5)*.20;
		a = smoothstep(.96-p,1.06-p,fold);
	} else {
		ink = vec3(.87,.88,.86);
		a = smoothstep(0.,1.,p);
	}
	// Finite feather at both endpoints, without flickering time-dependent noise.
	a = max(a,smoothstep(.88,1.,p));
	COLOR = vec4(ink,clamp(a*smoothstep(0.,gentle ? .22 : .07,p),0.,1.));
}"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	return mat


func show_death_scene(fx: String, progress: float, veil: int = -1, gentle: bool = false) -> void:
	if not is_instance_valid(_death_fade): return
	var info := death_style(fx)
	_death_mask_style = int(info[0]) if veil < 0 else veil
	var mat := _death_fade.material as ShaderMaterial
	if mat == null:
		_death_fade.visible = progress > 0
		return
	mat.set_shader_parameter("style",_death_mask_style)
	mat.set_shader_parameter("gentle",gentle)
	var tint: Color = info[1] if veil<0 else Color("#050709")
	if veil==1: tint = Color("#071014")
	mat.set_shader_parameter("tint",tint)
	mat.set_shader_parameter("progress", clampf(progress, 0.0, 1.0))
	_death_fade.visible = progress > 0.0


func death_scene_style() -> int:
	return _death_mask_style


func _memory_surface(darkening: float, grain: float, cold: bool) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://game/presentation/ui/memory_print.gdshader")
	mat.set_shader_parameter("darkening",darkening)
	mat.set_shader_parameter("grain",grain)
	mat.set_shader_parameter("ink",Color("#0c0c0c") if cold else Color("#191919"))
	return mat


func _slide_death_sheet() -> void:
	if not death_panel.visible: return
	var end := _death_words.position
	_death_words.position.y += 24
	if is_instance_valid(_death_slide): _death_slide.kill()
	_death_slide = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_death_slide.tween_property(_death_words,"position",end,.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _card_label(parent: Control) -> Label:
	var line := Label.new()
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(line)
	return line


func show_death_card(message: String, epitaph: String, cause: String, hints: PackedStringArray, achieved: PackedStringArray = PackedStringArray(), score_line: String = "", source: String = "", first := false, coop := false) -> void:
	var entry := {}
	for row: Dictionary in CampusData.archive().deaths:
		if row.id == source:
			entry = row
			break
	_death_art.texture = UIArt.memory(source)
	_death_art.visible = _death_art.texture != null
	_death_title.text = entry.get("n","最后的记忆")
	_death_badge.visible = first
	_death_epitaph.text = "「%s」"%epitaph if epitaph != "" else ""
	_death_epitaph.visible = not epitaph.is_empty()
	var experience := PackedStringArray(["我的经历"])
	if not String(entry.get("d","")).is_empty(): experience.append(entry.d)
	if message != "" and message != entry.get("d",""): experience.append(message)
	_death_text.text = "\n".join(experience)
	var review := PackedStringArray(["复盘"])
	if cause != "": review.append("原因　"+cause)
	var omen: String = DeathSceneCatalog.PRECUE.get(source,"")
	if omen != "": review.append("你可能错过的信号　"+omen)
	for hint: String in hints: review.append("提示　"+hint)
	_death_review.text = "\n".join(review)
	_death_score.text = ("本局新达成\n"+"\n".join(achieved)+"\n" if not achieved.is_empty() else "")+score_line
	_death_score.visible = _death_score.text != ""
	_death_restart.visible = not coop
	death_panel.show()
	_death_scroll.scroll_vertical = 0
	_fit_documents.call_deferred()
	if is_instance_valid(_death_reveal): _death_reveal.kill()
	_death_reveal = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel()
	_slide_death_sheet.call_deferred()
	var sections: Array[Control] = [_death_art,_death_title.get_parent(),_death_epitaph,_death_text,_death_review,_death_score]
	for i in sections.size():
		sections[i].modulate.a = 0
		_death_reveal.tween_property(sections[i],"modulate:a",1.0,.4 if i == 0 else .22).set_delay(0 if i == 0 else .34+.12*i)


## The locker slits (old #hideslits): a dark screen with thin lit lines.
var _hide_overlay: Control


func show_hiding(on: bool) -> void:
	if _hide_overlay == null:
		_hide_overlay = Control.new()
		_hide_overlay.name = "HideSlits"
		_hide_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hide_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var dark := ColorRect.new()
		dark.color = Color(0.02, 0.025, 0.03, 0.96)
		dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_hide_overlay.add_child(dark)
		for i in 6:
			var slit := ColorRect.new()
			slit.color = Color(0.45, 0.5, 0.52, 0.35)
			slit.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slit.anchor_left = 0.2
			slit.anchor_right = 0.8
			slit.anchor_top = 0.25 + i * 0.075
			slit.anchor_bottom = 0.25 + i * 0.075
			slit.offset_bottom = 6
			_hide_overlay.add_child(slit)
		$Root.add_child(_hide_overlay)
		$Root.move_child(_hide_overlay, 0)
	_hide_overlay.visible = on


## Achievements list: unlocked entries show their memory line, locked ones only the name.
var ach_panel: PanelContainer
var _ach_list: VBoxContainer
var _ach_head: Label


var _ach_tab := "全部"
var _ach_tabs: HFlowContainer
var _list_extra: Button


## Tabs 全部 / 普通 / 精英 / 史诗 (achievements-ui.js); the head always counts all of them.
func show_achievements(entries: Array, points: int, tab: String = "") -> void:
	if tab != "":
		_ach_tab = tab
	var rows: Array = []
	var got := 0
	for e: Dictionary in entries:
		var text := "%s · %s" % [e["tier"], e["name"]]
		if e.has("progress"):
			text += "  （%d / %d）" % [e["progress"]["n"], e["progress"]["of"]]
		if e["unlocked"]:
			got += 1
		if _ach_tab == "全部" or e["tier"] == _ach_tab:
			rows.append({"id": e.get("id", ""), "text": text, "on": e["unlocked"], "memo": e["memo"]})
	show_list("成就  %d / %d　·　积分 %d" % [got, entries.size(), points], rows)
	if _ach_tabs == null:
		_ach_tabs = HFlowContainer.new()
		_ach_tabs.name = "AchievementTabs"
		var box: Node = _ach_head.get_parent()
		box.add_child(_ach_tabs)
		box.move_child(_ach_tabs, 1)
	for c in _ach_tabs.get_children():
		c.queue_free()
	_ach_tabs.show()
	for name: String in ["全部", "普通", "精英", "史诗"]:
		var b := Button.new()
		b.name = "Tab_" + name
		b.text = name
		b.toggle_mode = true
		b.button_pressed = name == _ach_tab
		b.pressed.connect(func() -> void: show_achievements(entries, points, name))
		_ach_tabs.add_child(b)


## The death archive: every real cause of death gets a file the first time it happens.
func show_archive(rows: Array, known: int, total: int) -> void:
	var list: Array = []
	for r: Dictionary in rows:
		var caption: String = "%02d · %s%s" % [r["no"],r["name"],"  ×%d"%r["count"] if r["count"]>1 else ""] if r["on"] else "编号 %02d"%r["no"]
		list.append({"id":r.get("id",""),"text":caption,"on":r["on"],"memo":r["memo"]})
	show_list("CG 档案馆 · 死亡与结局  已记录 %d / %d" % [known, total], list)


## A scrolling list over the menu: rows of {text, on, memo}; locked rows show their text only.
func show_list(head: String, rows: Array) -> void:
	if ach_panel == null:
		ach_panel = PanelContainer.new()
		ach_panel.name = "AchievementsPanel"
		ach_panel.resized.connect(_center_list)
		ach_panel.minimum_size_changed.connect(func() -> void: _resize_list.call_deferred())
		ach_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		ach_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		ach_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		ach_panel.custom_minimum_size = Vector2(560, 0)
		ach_panel.add_theme_stylebox_override("panel", UISkin.panel(16))
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		_ach_head = Label.new()
		_ach_head.theme_type_variation = "HeadingLabel"
		_ach_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_ach_head.add_theme_color_override("font_color", UISkin.INK)
		box.add_child(_ach_head)
		var scroll := TouchScroll.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		scroll.custom_minimum_size = Vector2(520, 360)
		_ach_list = VBoxContainer.new()
		_ach_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_ach_list.add_theme_constant_override("separation",10)
		scroll.add_child(_ach_list)
		box.add_child(scroll)
		var close := Button.new()
		close.text = "关闭"
		close.theme_type_variation = "QuietButton"
		close.custom_minimum_size.y = 44
		close.pressed.connect(func() -> void: ach_panel.visible = false)
		box.add_child(close)
		ach_panel.add_child(box)
		_add_menu_sheet(ach_panel)
	if is_instance_valid(_ach_tabs): _ach_tabs.hide()
	(_ach_list.get_parent() as TouchScroll).stop_motion()
	if is_instance_valid(_list_extra):
		_list_extra.hide()
		_list_extra.queue_free()
		_list_extra = null
	for child in _ach_list.get_children():
		_ach_list.remove_child(child)
		child.queue_free()
	for r: Dictionary in rows:
		var row := UISkin.card(_ach_list)
		var details := HBoxContainer.new()
		details.add_theme_constant_override("separation", 12)
		var art := UIArt.view(UIArt.entry(String(r.get("id", "")), bool(r["on"])), Vector2(76, 76))
		art.name = "EntryArt_" + String(r.get("id", "legacy")).replace(":", "_").replace(".", "_")
		details.add_child(art)
		var line := Label.new()
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var text := String(r["text"])
		if r["on"] and not String(r["memo"]).is_empty():
			text += "\n    " + String(r["memo"])
		line.text = ("✓ " if r["on"] else "· ") + text
		line.add_theme_color_override("font_color",UISkin.INK if r["on"] else UISkin.MUTED)
		details.add_child(line)
		row.add_child(details)
		var action: Callable = r.get("action",Callable())
		if action.is_valid():
			var replay := Button.new()
			replay.text = r.get("label","查看")
			replay.custom_minimum_size.y = 44
			replay.set_meta("entry_id",r.get("id",""))
			replay.pressed.connect(action)
			row.add_child(replay)
			if r.get("omen",false):
				var omen := Button.new()
				omen.text = "只看前兆"
				omen.custom_minimum_size.y = 48
				omen.pressed.connect(archive_omen_requested.emit.bind(String(r.id)))
				row.add_child(omen)
	_ach_head.text = head
	_resize_list()
	ach_panel.visible = true


func list_tabs(tabs: Array) -> void:
	if _ach_tabs == null:
		_ach_tabs = HFlowContainer.new()
		_ach_head.get_parent().add_child(_ach_tabs)
		_ach_head.get_parent().move_child(_ach_tabs,1)
	for child in _ach_tabs.get_children():
		_ach_tabs.remove_child(child)
		child.queue_free()
	for tab: Dictionary in tabs:
		var button := Button.new()
		button.text = tab["text"]
		button.toggle_mode = true
		button.button_pressed = tab.get("on",false)
		button.custom_minimum_size.y = 44
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(tab["action"])
		_ach_tabs.add_child(button)
	_ach_tabs.show()
	_resize_list()


func list_footer(text: String, action: Callable) -> void:
	_list_extra = Button.new()
	_list_extra.text = text
	_list_extra.pressed.connect(action)
	_ach_head.get_parent().add_child(_list_extra)
	_resize_list()


func focus_list_entry(id: String) -> void:
	var first: Button
	for child in _ach_list.find_children("*","Button",true,false):
		if child is Button:
			if first == null: first = child
			if id != "" and child.get_meta("entry_id","") == id:
				child.grab_focus()
				return
	if first != null: first.grab_focus()


func _resize_list() -> void:
	if not is_instance_valid(ach_panel): return
	var view := get_viewport().get_visible_rect().size
	var width := minf(720,maxf(240,view.x-32))
	var scroll := _ach_list.get_parent() as ScrollContainer
	_ach_head.custom_minimum_size.x = width-32
	_ach_head.size.x = width-32
	_ach_list.custom_minimum_size.x = width-46
	var fixed := 32.0
	for child in _ach_head.get_parent().get_children():
		if child is Control and child != scroll and child.visible:
			fixed += child.get_combined_minimum_size().y + 8
	scroll.custom_minimum_size = Vector2(width-32,maxf(60,minf(390,view.y-fixed-32)))
	ach_panel.custom_minimum_size = Vector2(width,0)
	ach_panel.reset_size()
	_center_list()


func _center_list() -> void:
	if is_instance_valid(ach_panel):
		ach_panel.position = (get_viewport().get_visible_rect().size-ach_panel.size)*.5


## The text opening runs while the game is paused. Each page can be advanced early.
const OPENING_PAGE := 3.4
## After-hours corridor cover. MenuPreview can replace it with the baked campus panorama.
func _build_menu_photo() -> void:
	var pic := UIArt.view(preload("res://assets/ui/menu_key_art.jpg"), Vector2.ZERO)
	pic.name = "MenuPhoto"
	var tones := UISkin.monochrome().duplicate() as ShaderMaterial
	tones.set_shader_parameter("keep_emergency_red", true)
	pic.material = tones
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.add_child(pic)
	menu.move_child(pic, 1)
	if menu.has_node("Backdrop"):
		(menu.get_node("Backdrop") as ColorRect).color = UISkin.SHADE


var _cut_fade: ColorRect
var _cut_active := false
var _cut_caption: Label


## Over the live cutscenes: a black fade (0 clear … 1 black) and a caption line at the bottom.
## body.cut: while a cutscene plays the regular HUD is hidden.
func cut_mode(on: bool) -> void:
	_cut_active = on
	if on: _clear_captions()
	if on:
		show_notice("") # Cut captions replace the last ordinary line, as os(..., OS_FORCE) did.
		clear_touch()
	_refresh_play_controls()


func cut_fade(v: float) -> void:
	if _cut_fade == null:
		_cut_fade = ColorRect.new()
		_cut_fade.name = "CutFade"
		_cut_fade.color = Color.BLACK
		_cut_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cut_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_cut_fade.process_mode = Node.PROCESS_MODE_ALWAYS
		$Root.add_child(_cut_fade)
	_cut_fade.modulate.a = clampf(v, 0.0, 1.0)
	_cut_fade.visible = v > 0.001


var _import_panel: PanelContainer
var _import_text: TextEdit
var _import_msg: Label
var _import_scroll: TouchScroll
var _death_scroll: TouchScroll


## 导入旧存档: paste the old save's JSON (the localStorage entry "wdfz3d"), see game/features/compatibility/legacy_save.gd.
func show_import() -> void:
	if _import_panel == null:
		_import_panel = PanelContainer.new()
		_import_panel.name = "LegacyImport"
		_import_panel.minimum_size_changed.connect(func() -> void: _fit_documents.call_deferred())
		_import_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		_import_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_import_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		_import_panel.add_theme_stylebox_override("panel", UISkin.panel(14))
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		var head := Label.new()
		head.text = "导入旧版存档"
		head.theme_type_variation = "HeadingLabel"
		box.add_child(head)
		_import_scroll = TouchScroll.new()
		_import_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_import_scroll.follow_focus = true
		var body := VBoxContainer.new()
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.add_theme_constant_override("separation",8)
		_import_scroll.add_child(body)
		box.add_child(_import_scroll)
		var help := Label.new()
		help.text = "把旧版网页存档（浏览器里键名 wdfz3d 的那段 JSON）贴在下面。接续位置、时间、背包、路线、巡察、异象与调查记录。导入前会校验整局；不支持的 DLC 存档会说明原因。原文保留在新档中，这一局标记为「从旧存档继续」。"
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		help.modulate = Color(1, 1, 1, 0.75)
		body.add_child(help)
		_import_text = TextEdit.new()
		_import_text.name = "ImportText"
		_import_text.custom_minimum_size = Vector2(0, 180)
		body.add_child(_import_text)
		_import_msg = Label.new()
		_import_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_import_msg.add_theme_color_override("font_color", UISkin.INK)
		body.add_child(_import_msg)
		var row := HFlowContainer.new()
		var go := Button.new()
		go.name = "ImportGo"
		go.text = "导入并开始"
		go.theme_type_variation = "PrimaryButton"
		go.custom_minimum_size.y = 44
		go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		go.pressed.connect(func() -> void: legacy_import_requested.emit(_import_text.text))
		row.add_child(go)
		var close := Button.new()
		close.name = "ImportClose"
		close.text = "关闭"
		close.custom_minimum_size.y = 44
		close.pressed.connect(func() -> void: _import_panel.visible = false)
		row.add_child(close)
		box.add_child(row)
		_import_panel.add_child(box)
		_add_menu_sheet(_import_panel)
	_import_msg.text = ""
	_import_panel.visible = true
	_import_scroll.scroll_vertical = 0
	_fit_documents.call_deferred()


func show_import_result(error: String) -> void:
	if _import_panel == null:
		return
	if error.is_empty():
		_import_panel.visible = false
	else:
		_import_msg.text = "没有导入：" + error
		_fit_documents.call_deferred()


var _cut_flash: ColorRect


## White flash over a cutscene (0 clear … 1 white).
func cut_flash(v: float) -> void:
	if _cut_flash == null:
		_cut_flash = ColorRect.new()
		_cut_flash.name = "CutFlash"
		_cut_flash.color = Color.WHITE
		_cut_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cut_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_cut_flash.process_mode = Node.PROCESS_MODE_ALWAYS
		$Root.add_child(_cut_flash)
	_cut_flash.modulate.a = clampf(v, 0.0, 1.0)
	_cut_flash.visible = v > 0.001


func cut_caption(text: String) -> void:
	if _cut_caption == null:
		_cut_caption = Label.new()
		_cut_caption.name = "CutCaption"
		_cut_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cut_caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		_cut_caption.offset_top = -150.0
		_cut_caption.offset_bottom = -60.0
		_cut_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_cut_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_cut_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_style_hud_text(_cut_caption)
		_cut_caption.add_theme_font_size_override("font_size", 27 if subtitle_mode == 2 else 24)
		_cut_caption.process_mode = Node.PROCESS_MODE_ALWAYS
		$Root.add_child(_cut_caption)
	_cut_caption.text = text
	_cut_caption.visible = not text.is_empty()


var opening_panel: Control
var _opening_text: Label
var _opening_pages: PackedStringArray
var _opening_i := -1
var _opening_t := 0.0


func show_opening(character: String = StudentCast.DEFAULT, after_exam: bool = false) -> void:
	if opening_panel == null:
		opening_panel = ColorRect.new()
		opening_panel.name = "Opening"
		(opening_panel as ColorRect).color = Color(0, 0, 0, 1)
		opening_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		opening_panel.process_mode = Node.PROCESS_MODE_ALWAYS
		_opening_text = Label.new()
		_opening_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_opening_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_opening_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_opening_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_opening_text.add_theme_font_size_override("font_size", 26)
		_opening_text.offset_left = 72.0
		_opening_text.offset_right = -72.0
		opening_panel.add_child(_opening_text)
		var skip := Button.new()
		skip.text = "跳过"
		skip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		skip.position -= Vector2(110, 70)
		skip.pressed.connect(func() -> void: _end_opening(true))
		opening_panel.add_child(skip)
		opening_panel.gui_input.connect(func(e: InputEvent) -> void:
			if (e is InputEventMouseButton and e.pressed) or (e is InputEventScreenTouch and e.pressed):
				_next_opening())
		$Root.add_child(opening_panel)
	_opening_pages = PackedStringArray([OpeningStory.CLASSROOM, OpeningStory.WAKE, OpeningStory.NEXT]) if after_exam else OpeningStory.pages(character)
	_opening_i = 0
	_opening_t = 0.0
	_opening_text.text = _opening_pages[0]
	opening_panel.visible = true


func opening_on() -> bool:
	return opening_panel != null and opening_panel.visible


func _next_opening() -> void:
	if not opening_on():
		return
	_opening_i += 1
	_opening_t = 0.0
	if _opening_i >= _opening_pages.size():
		_end_opening(false)
	else:
		_opening_text.text = _opening_pages[_opening_i]


func _end_opening(skipped: bool) -> void:
	if not opening_on():
		return
	opening_panel.visible = false
	opening_finished.emit(skipped)


func tick_opening(delta: float) -> void:
	if not opening_on():
		return
	_opening_t += delta
	if _opening_t >= maxf(OPENING_PAGE, float(_opening_text.text.length()) / 6.0):
		_next_opening()


## One world pass under the HUD: original grading and low-SAN feedback.
var _sense: ScenePost


func scene_post() -> ScenePost:
	if _sense == null:
		_sense = ScenePost.new()
		var world_layer := CanvasLayer.new()
		world_layer.name = "WorldGrading"
		world_layer.layer = -2
		add_child(world_layer)
		world_layer.add_child(_sense)
		_sense.visible = _mode != "menu"
	return _sense


func show_sensory(v: Dictionary, blink: float, t: float) -> void:
	glass.state.uneasy = float(v.get("tunnel",0.0))>0.01 or float(v.get("warp",0.0))>0.01
	scene_post().sensory(v,blink,t)
	glass.state.clean=scene_post().normal()


func set_normal_world(value: float) -> void:
	var post := scene_post()
	post.world_normal = clampf(value,0.0,1.0)
	glass.state.clean = post.normal()
	post.parameter("normal",post.normal())


func reset_post() -> void:
	scene_post().reset()


# ---- settings (settings.js): a panel over the menu or the pause screen ----

var settings_panel: GameSettingsPanel


func apply_glass_settings(values: Dictionary) -> void:
	glass.configure(values)
	subtitle_mode = int(values.get("sub",1))
	if is_instance_valid(_cut_caption):
		_cut_caption.add_theme_font_size_override("font_size", 27 if subtitle_mode == 2 else 24)
	_glass_quality_changed()

func _glass_quality_changed() -> void:
	if is_instance_valid(settings_panel):
		settings_panel.actual_glass = glass.actual_label()
		if settings_panel.visible and not settings_panel.values.is_empty(): settings_panel.set_values(settings_panel.values)

func show_settings(values: Dictionary, bindings: Dictionary = {}) -> void:
	if settings_panel == null:
		settings_panel = GameSettingsPanel.new()
		settings_panel.actual_glass = glass.actual_label()
		settings_panel.fullscreen_toggle_allowed = fullscreen_toggle_allowed
		settings_panel.reduce_motion = reduce_motion
		settings_panel.hide()
		_add_menu_sheet(settings_panel)
		settings_panel.setting_changed.connect(func(key: String, value: int) -> void: setting_changed.emit(key,value))
		settings_panel.layout_requested.connect(show_touch_layout_editor)
		settings_panel.binding_changed.connect(func(a: String, slot: int, key: int) -> void: binding_changed.emit(a, slot, key))
		settings_panel.binding_cleared.connect(func(a: String, slot: int) -> void: binding_cleared.emit(a, slot))
		settings_panel.bindings_reset.connect(func(a: String) -> void: bindings_reset.emit(a))
	if not bindings.is_empty():
		settings_panel.set_bindings(bindings)
	settings_panel.open(values)


func bindings_saved(bindings: Dictionary, note: String) -> void:
	if is_instance_valid(settings_panel): settings_panel.set_bindings(bindings, note)


func _fit_settings() -> void:
	if is_instance_valid(settings_panel): settings_panel.fit()


func settings_saved(values: Dictionary, success: bool) -> void:
	if is_instance_valid(settings_panel): settings_panel.saved(values,success)


func apply_menu_scale(pct: int) -> void:
	menu_screen.interface_scale = pct / 100.0
	pause_screen.interface_scale = pct / 100.0
	menu_screen.refit()
	pause_screen.refit()


func apply_text_scale(pct: int) -> void:
	var theme := BASE_THEME.duplicate() as Theme
	theme.default_font_size = roundi(16.0 * float(pct) / 100.0)
	$Root.theme = theme
	_text_scale = pct / 100.0
	%Runtime.add_theme_font_size_override("font_size", roundi(16.0 * _text_scale))
	_status_line.add_theme_font_size_override("font_size", roundi(13.0 * _text_scale))
	_update_guidance_size()


var _text_scale := 1.0
var _hint_scale := 1.0
var _touch_percent := 100
var _touch_layout: Dictionary = {}
var _touch_buttons := {}   # layout ID -> TouchActionButton
var _layout_editor: TouchLayoutEditor


const TOP_TOUCH_IDS := ["tasks", "map", "pause"]


func _build_touch_tools() -> void:
	for id: String in ["manual", "torch", "hot1", "hot2", "tasks", "map", "bag", "lesson"]:
		var button := TouchActionButton.new()
		button.name = id.capitalize()
		button.text = TouchLayout.LABELS[id]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_touch_action.bind(id))
		(hud if id in TOP_TOUCH_IDS else touch_controls).add_child(button)
		button.style_symbol(id)
		_touch_buttons[id] = button
	%PauseButton.reparent(hud, false)
	_touch_buttons["pause"] = %PauseButton
	%PauseButton.style_symbol("pause")
	%PauseButton.focus_mode = Control.FOCUS_NONE
	%TouchInteract.style_symbol("interact")
	%TouchSprint.style_symbol("sprint")
	%TouchInteract.focus_mode = Control.FOCUS_NONE
	%TouchSprint.focus_mode = Control.FOCUS_NONE
	look_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	look_pad.offset_top = 70


func _touch_action(id: String) -> void:
	match id:
		"bag", "lesson":
			if touch_controls.is_visible_in_tree() and not _menu_covered and not choice_open():
				primary_requested.emit(id)
		"manual": manual_requested.emit()
		"torch": torch_requested.emit()
		"hot1", "hot2":
			var slot := 0 if id == "hot1" else 1
			select_hud_slot(slot)
			hot_requested.emit(slot)
		"tasks": _toggle_tasks()
		"map": map_requested.emit("")


func apply_touch_scale(pct: int, layout: Dictionary = {}) -> void:
	_touch_percent = pct
	_touch_layout = TouchLayout.normalize(layout)
	_refit_touch()


## The control that stands for a layout id.
func touch_control(id: String) -> Control:
	match id:
		"stick": return stick
		"sprint": return %TouchSprint
		"interact": return %TouchInteract
	return _touch_buttons.get(id) as Control


func _refit_touch() -> void:
	if _touch_buttons.is_empty():
		return
	clear_touch()
	var view := get_viewport().get_visible_rect().size
	var safe := UISkin.touch_safe_area(get_viewport())
	var reserved: Array[Rect2] = [TouchLayout.status_reserve(view, safe.position)]
	if _drive_mode == "driver":
		var pedals := _drive_pedals.get_combined_minimum_size()
		var bottom_right := safe.end - Vector2(24, 24)
		_drive_pedals.offset_left = bottom_right.x - view.x - pedals.x
		_drive_pedals.offset_right = bottom_right.x - view.x
		_drive_pedals.offset_top = bottom_right.y - view.y - pedals.y
		_drive_pedals.offset_bottom = bottom_right.y - view.y
		reserved.append(Rect2(bottom_right - pedals, pedals))
	var rects := TouchLayout.resolve(view, _touch_layout, _touch_percent, reserved, safe)
	var alpha := TouchLayout.opacity(_touch_layout)
	for id: String in TouchLayout.IDS:
		var c := touch_control(id)
		c.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		c.position = rects[id].position
		c.size = rects[id].size
		c.modulate.a = alpha
	stick.activation_area = TouchLayout.stick_area(view, rects["stick"]).intersection(safe)
	stick.draw_bounds = safe
	look_pad.anchor_left = stick.activation_area.end.x / maxf(1.0, view.x)
	var top := _hud_actions.get_parent() as Control
	top.offset_left = safe.position.x + 14.0
	top.offset_top = safe.position.y + 12.0
	top.offset_right = safe.end.x - view.x - 190.0
	_caption_stack.offset_bottom = -58.0 - (view.y - safe.end.y)
	_fit_status()
	_hot_icons.visible = not _touch_enabled


func _set_hud_hidden(hidden: bool) -> void:
	_hud_hidden = hidden
	hud.modulate.a = 0.0 if _hud_hidden else 1.0
	touch_controls.modulate.a = hud.modulate.a


func show_touch_layout_editor() -> void:
	if is_instance_valid(_layout_editor):
		return
	clear_touch()
	_layout_editor = TouchLayoutEditor.new()
	_layout_editor.layout = _touch_layout.duplicate(true)
	_layout_editor.percent = _touch_percent
	$Root.add_child(_layout_editor)
	_sync_menu_sheets()
	_layout_editor.tree_exited.connect(_sync_menu_sheets.call_deferred)
	if is_instance_valid(settings_panel):
		settings_panel.set_process_input(false)
		_layout_editor.tree_exited.connect(func() -> void:
			if is_instance_valid(settings_panel): settings_panel.set_process_input(true))
	_layout_editor.saved.connect(func(layout: Dictionary) -> void:
		touch_layout_changed.emit(layout)
		_layout_editor.queue_free())
	_layout_editor.cancelled.connect(func() -> void: _layout_editor.queue_free())


## sub: the size of guidance and transient notices.
func apply_hint_scale(mult: float) -> void:
	_sound_level = 0 if mult < 1.0 else (2 if mult > 1.0 else 1)
	if is_instance_valid(_sound_caption):
		if _sound_level == 0: _sound_caption.hide()
		_sound_caption.add_theme_font_size_override("font_size", 25 if _sound_level == 2 else 21)
	_hint_scale = mult
	_update_guidance_size()
	_player_caption.add_theme_font_size_override("font_size", 27 if _sound_level == 2 else 23)
	%Toast.add_theme_font_size_override("font_size", roundi(18.0 * mult))
	_fit_toast()


func _update_guidance_size() -> void:
	_guidance.add_theme_font_size_override("font_size", roundi(13.0 * _text_scale * _hint_scale))
	var task_height := touch_control("tasks").get_combined_minimum_size().y
	var text_padding := maxf(0.0, (task_height - _guidance.get_line_height()) * 0.5)
	_guidance.get_theme_stylebox("normal").content_margin_top = text_padding


## Film grain shares the world pass, so it never alters text or normal-world colours.
func set_grain(on: bool) -> void:
	scene_post().grain = on
	set_process(true)


var notes_panel: HandbookPanel


func show_notes(data: Dictionary) -> void:
	if not is_instance_valid(notes_panel):
		notes_panel = HandbookPanel.new()
		notes_panel.query_changed.connect(notes_requested.emit)
		notes_panel.focus_requested.connect(notes_focus_requested.emit)
		notes_panel.locate_requested.connect(map_route_requested.emit)
		notes_panel.action_requested.connect(handbook_action_requested.emit)
		notes_panel.dismissed.connect(documents_closed.emit)
		add_world_sheet(notes_panel)
	notes_panel.dock_rect=_pause_document_rect()
	notes_panel.open(data)


func notes_open() -> bool:
	return is_instance_valid(notes_panel) and notes_panel.visible


# ---- the map page: the campus plan or the sketch of a walked floor ----

var map_panel: PanelContainer
var map_view: MapView
var _map_select: OptionButton
var _map_route_select: OptionButton
var _map_head: Label
var _map_note: Label
var _map_scroll: TouchScroll
var _map_layout: BoxContainer
var _map_sidebar: VBoxContainer
var _map_legend: TouchScroll
var _map_header: HBoxContainer
var _map_close_button: Button
var _map_center_pending := false
var _map_generation := 0
var _map_zoom := 1.0


## options: [[id, label]] ("campus" is the plan); returns the view to configure.
func open_map(options: Array, selected: String, head: String, note: String, routes: Array = [], route: String = "") -> MapView:
	if map_panel == null:
		map_panel = PanelContainer.new()
		map_panel.name = "MapPanel"
		map_panel.minimum_size_changed.connect(func() -> void: _fit_map.call_deferred())
		map_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		map_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		map_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		map_panel.add_theme_stylebox_override("panel", UISkin.frameless(12))
		var outer := VBoxContainer.new()
		outer.add_theme_constant_override("separation", 6)
		_map_header = HBoxContainer.new()
		_map_header.add_theme_constant_override("separation", 10)
		var title := Label.new()
		title.text = "地图"
		title.theme_type_variation = "HeadingLabel"
		_map_header.add_child(title)
		_map_select = OptionButton.new()
		_map_select.name = "MapSelect"
		_map_select.custom_minimum_size.y = 44
		UIArt.button(_map_select, UIArt.nav("map"), 28)
		_map_select.fit_to_longest_item = false
		_map_select.clip_text = true
		_map_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_map_select.item_selected.connect(func(i: int) -> void: map_requested.emit(String(_map_select.get_item_metadata(i))))
		_map_header.add_child(_map_select)
		_map_close_button = Button.new()
		_map_close_button.text = "关闭"
		_map_close_button.theme_type_variation = "QuietButton"
		_map_close_button.custom_minimum_size = Vector2(60, 44)
		_map_close_button.pressed.connect(_close_map)
		_map_header.add_child(_map_close_button)
		outer.add_child(_map_header)
		_map_layout = BoxContainer.new()
		_map_layout.add_theme_constant_override("separation", 14)
		outer.add_child(_map_layout)
		_map_scroll = TouchScroll.new()
		_map_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		map_view = MapView.new()
		map_view.name = "MapView"
		map_view.scroll_min_width = 0
		_map_scroll.add_child(map_view)
		_map_layout.add_child(_map_scroll)
		_map_sidebar = VBoxContainer.new()
		_map_sidebar.add_theme_constant_override("separation", 8)
		_map_layout.add_child(_map_sidebar)
		_map_head = Label.new()
		_map_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_map_head.add_theme_color_override("font_color", UISkin.ACCENT)
		_map_sidebar.add_child(_map_head)
		_map_route_select = OptionButton.new()
		_map_route_select.name = "MapRoute"
		_map_route_select.custom_minimum_size.y = 44
		_map_route_select.fit_to_longest_item = false
		_map_route_select.clip_text = true
		_map_route_select.item_selected.connect(func(i: int) -> void: map_route_requested.emit(String(_map_route_select.get_item_metadata(i))))
		_map_sidebar.add_child(_map_route_select)
		_map_legend = TouchScroll.new()
		_map_legend.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_map_legend.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_map_sidebar.add_child(_map_legend)
		_map_note = Label.new()
		_map_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_map_note.modulate = Color(1, 1, 1, 0.88)
		_map_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_map_legend.add_child(_map_note)
		var tools := HBoxContainer.new()
		for spec: Array in [["−", "缩小", -1.0], ["+", "放大", 1.0], ["定位", "回到当前位置", 0.0]]:
			var button := Button.new()
			button.text = spec[0]
			button.tooltip_text = spec[1]
			button.accessibility_name = spec[1]
			button.custom_minimum_size = Vector2(44, 44)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.pressed.connect(_zoom_map.bind(float(spec[2])))
			tools.add_child(button)
		_map_sidebar.add_child(tools)
		map_panel.add_child(outer)
		add_world_sheet(map_panel)
	if not map_panel.visible: _map_zoom = 1.0
	_map_select.clear()
	for o: Array in options:
		_map_select.add_item(String(o[1]))
		_map_select.set_item_metadata(_map_select.item_count - 1, String(o[0]))
		if o[0] == selected:
			_map_select.select(_map_select.item_count - 1)
	_map_route_select.clear()
	_map_route_select.visible = selected == "campus" and routes.size() > 1
	if _map_route_select.visible:
		_map_route_select.add_item("选择调查方向（%d 条线索）" % routes.size())
		var selected_route := 0
		for lead: Array in routes:
			_map_route_select.add_item(String(lead[1]))
			var index := _map_route_select.item_count - 1
			_map_route_select.set_item_metadata(index, String(lead[0]))
			if lead[0] == route: selected_route = index
		_map_route_select.select(selected_route)
		_map_route_select.set_item_disabled(0, true)
	_map_head.text = head
	_map_note.text = note + ("\n\n箭头标记你的位置与朝向，圆点标记调查地点。" if selected == "campus" else "")
	map_panel.visible = true
	map_panel.move_to_front()
	_map_generation += 1
	_map_center_pending = true
	_map_scroll.scroll_vertical = 0
	_map_scroll.scroll_horizontal = 0
	_fit_map.call_deferred()
	return map_view


func _fit_map() -> void:
	if not is_instance_valid(map_panel) or not map_panel.visible: return
	var region:=_pause_document_rect()
	var screen := region.size if region.has_area() else get_viewport().get_visible_rect().size
	var width := minf(660.0,screen.x if region.has_area() else screen.x-24.0)
	var style := map_panel.get_theme_stylebox("panel")
	var inner_width := width - style.get_minimum_size().x
	var wide := inner_width >= 500.0
	var side_width := clampf(inner_width * .36, 164.0, 220.0) if wide else inner_width
	var picture_width := inner_width - side_width - 14.0 if wide else inner_width
	var header_height := _map_header.get_combined_minimum_size().y + 6.0
	var body_height := minf(540.0, screen.y - style.get_minimum_size().y - header_height - 24.0)
	_map_layout.vertical = not wide
	_map_sidebar.custom_minimum_size.x = side_width if wide else 0.0
	_map_head.size.x = side_width
	_map_note.size.x = side_width - 8.0
	_map_legend.custom_minimum_size.y = 40.0 if wide else 58.0
	if not wide:
		body_height -= 14.0 + _map_sidebar.get_combined_minimum_size().y
	map_panel.custom_minimum_size.x = width
	var height := maxf(60.0, body_height)
	map_view.scroll_max_height = height
	if not map_view.plan.is_empty():
		map_view.show_plan(map_view.plan, Vector2(picture_width - 14.0, height - 10.0), _map_zoom)
	elif not map_view.room.is_empty():
		map_view.show_floor(map_view.room, map_view.seen, map_view.label_of, map_view.me, map_view.ang, map_view.here, picture_width - 14.0, _map_zoom)
	_map_scroll.custom_minimum_size = Vector2(0.0, height)
	map_panel.reset_size()
	map_panel.position = region.position+(screen-map_panel.size)*.5
	if _map_center_pending:
		_map_center_pending = false
		_center_map_player.call_deferred(_map_generation)


func _center_map_player(generation: int) -> void:
	# Scroll ranges settle after the container has wrapped the header and legend.
	await get_tree().process_frame
	await get_tree().process_frame
	if generation != _map_generation or not is_instance_valid(map_view) or not map_panel.visible: return
	var pixel := map_view.player_pixel()
	if not pixel.is_finite(): return
	_map_scroll.scroll_horizontal = maxi(0, roundi(pixel.x - _map_scroll.size.x * .5))
	_map_scroll.scroll_vertical = maxi(0, roundi(pixel.y - _map_scroll.size.y * .5))


func _zoom_map(direction: float) -> void:
	_map_zoom = clampf(_map_zoom * pow(1.55, direction), 1.0, 4.0)
	_map_center_pending = true
	_fit_map()


func _close_map() -> void:
	if not is_instance_valid(map_panel) or not map_panel.visible: return
	map_panel.hide()
	documents_closed.emit()


func crack_glass() -> void:
	glass.state.crack_left = 0.15 if not glass.state.reduced else 0.0


func sensory_on() -> bool:
	return _sense != null and _sense.sensory_active


## The lab3 maintenance terminal (TerminalUI): output, a command line, help / hint buttons, exit.
var terminal_panel: PanelContainer
var _term_out: RichTextLabel
var _term_status: Label
var _term_line: LineEdit


func show_terminal(history: String, status: String) -> void:
	if terminal_panel == null:
		terminal_panel = PanelContainer.new()
		terminal_panel.name = "TerminalPanel"
		terminal_panel.visible = false
		terminal_panel.minimum_size_changed.connect(func() -> void: _fit_documents.call_deferred())
		terminal_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		terminal_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		terminal_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		terminal_panel.add_theme_stylebox_override("panel", UISkin.frameless(12))
		var box := VBoxContainer.new()
		var head := Label.new()
		head.text = "机房 · 模拟 Linux 终端　（世界仍在运行。留意脚步与灯光；Esc 退出）"
		head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UIArt.heading(box, head.text, UIArt.surface("terminal"), UISkin.ACCENT)
		head.free()
		_term_status = Label.new()
		_term_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_term_status.add_theme_color_override("font_color", UISkin.MUTED)
		box.add_child(_term_status)
		_term_out = RichTextLabel.new()
		_term_out.scroll_following = true
		_term_out.selection_enabled = true
		_term_out.add_theme_color_override("default_color", UISkin.INK)
		box.add_child(_term_out)
		_term_line = LineEdit.new()
		_term_line.name = "TerminalInput"
		_term_line.custom_minimum_size.y = 44
		_term_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_term_line.placeholder_text = "help"
		_term_line.max_length = 4096
		_term_line.text_submitted.connect(func(t: String) -> void:
			terminal_command.emit(t)
			_term_line.text = ""
			_term_line.grab_focus())
		box.add_child(_term_line)
		var row := HFlowContainer.new()
		for pair: Array in [["执行", ""], ["帮助", "help"], ["线索位置", "campusctl hint 1"], ["关联方法", "campusctl hint 2"], ["退出", "__exit"]]:
			var b := Button.new()
			b.text = pair[0]
			b.custom_minimum_size.y = 44
			if pair[1] == "__exit": b.name = "TerminalExit"
			var cmd: String = pair[1]
			b.pressed.connect(func() -> void:
				if cmd == "__exit":
					hide_terminal()
					terminal_closed.emit()
				elif cmd == "":
					terminal_command.emit(_term_line.text)
					_term_line.text = ""
				else:
					terminal_command.emit(cmd))
			row.add_child(b)
		box.add_child(row)
		terminal_panel.add_child(box)
		add_world_sheet(terminal_panel)
	_term_out.text = history
	_term_status.text = status
	if not terminal_panel.visible:
		terminal_panel.visible = true
		_term_line.grab_focus()
	_fit_documents.call_deferred()


func hide_terminal() -> void:
	if terminal_panel != null:
		_term_line.release_focus()
		terminal_panel.visible = false


func _fit_documents() -> void:
	PanelLayout.fit(_import_panel,_import_scroll,620,380)
	PanelLayout.fit(terminal_panel,_term_out,720,320)
	if is_instance_valid(_death_text):
		var narrow := mini(get_window().size.x,roundi(get_viewport().get_visible_rect().size.x)) < 960
		_death_layout.vertical = narrow
		_death_art.custom_minimum_size = Vector2(0,138) if narrow else Vector2(214,196)
		PanelLayout.fit(death_panel,_death_scroll,580 if narrow else 900,minf(435,_death_layout.get_combined_minimum_size().y))


func terminal_open() -> bool:
	return terminal_panel != null and terminal_panel.visible


## Ending card (story.js showEndingCard): tag, title, lines, day/time, back to the menu.
var ending_panel: PanelContainer
var _ending_text: Label
var _ending_papers: EndingPapers
var _ending_scroll: TouchScroll
var _ending_art: TextureRect
var _ending_evidence: Label
var _ending_title: Label
var _ending_tag: Label
var _ending_meta: Label
var _ending_backdrop: TextureRect
var _card_texture: Texture2D
var _card_memory := ""
var _card_top_angle := 0.0
var _card_top_fov := 72.0
var _ending_elapsed := 0.0
var _ending_tag_text := ""
var _card_film: SubViewport
var _card_top: InceptionScene
var _card_cam: Camera3D


func set_wuda_armed(armed: bool, tell: bool = false) -> void:
	%SchoolName.modulate = Color("bbbbbb") if armed else Color.WHITE
	if tell:
		menu_screen.show_memory("……你想起来了：你家就住在珞珈山下。" if armed else "……还是当个普通的转学生吧。")


func set_ending_wake(shown: bool) -> void:
	if is_instance_valid(_ending_wake):
		_ending_wake.visible=shown
		_fit_ending.call_deferred()


func show_ending(title: String, tag: String, lines: Array, meta: String, achieved: PackedStringArray = PackedStringArray(), result_note: String = "", ending_id: String = "", evidence: Dictionary = {}, on_return: Callable = Callable()) -> void:
	if ending_panel == null:
		ending_panel = PanelContainer.new()
		ending_panel.name = "EndingPanel"
		ending_panel.hide()
		ending_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		ending_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		ending_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		ending_panel.custom_minimum_size = Vector2(520, 0)
		ending_panel.minimum_size_changed.connect(func() -> void: _fit_ending.call_deferred())
		var outer := VBoxContainer.new()
		outer.add_theme_constant_override("separation",12)
		ending_panel.add_child(outer)
		_ending_scroll=TouchScroll.new()
		_ending_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
		outer.add_child(_ending_scroll)
		var box := VBoxContainer.new()
		box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation", 14)
		_ending_art = UIArt.view(null, Vector2(0, 172))
		_ending_art.name = "EndingIllustration"
		box.add_child(_ending_art)
		_ending_tag = _card_label(box)
		_ending_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_ending_title = _card_label(box)
		_ending_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_ending_title.add_theme_font_size_override("font_size",28)
		_ending_text = Label.new()
		_ending_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_ending_text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
		_ending_text.custom_minimum_size = Vector2.ZERO
		_ending_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(_ending_text)
		_ending_evidence = _card_label(box)
		_ending_evidence.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
		var evidence_font: Font = BASE_THEME.default_font
		if evidence_font is SystemFont:
			var pen := SystemFont.new()
			pen.font_names = PackedStringArray(["KaiTi","STKaiti","Noto Serif CJK SC","serif"])
			pen.fallbacks = [evidence_font]
			evidence_font = pen
		_ending_evidence.add_theme_font_override("font",evidence_font)
		_ending_meta = _card_label(box)
		_ending_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_ending_papers = EndingPapers.new()
		_ending_papers.name = "PhysicalPapers"
		box.add_child(_ending_papers)
		_ending_scroll.add_child(box)
		_ending_note = Label.new()
		_ending_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_ending_note.modulate = Color(1, 1, 1, 0.6)
		outer.add_child(_ending_note)
		var actions := HFlowContainer.new()
		actions.add_theme_constant_override("h_separation",8)
		outer.add_child(actions)
		_ending_results = Button.new()
		_ending_results.name = "EndingResults"
		_ending_results.text = "结算"
		_ending_results.custom_minimum_size = Vector2(144,60)
		_ending_results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_ending_results.pressed.connect(func() -> void: results_requested.emit())
		actions.add_child(_ending_results)
		_ending_wake=Button.new()
		_ending_wake.name="EndingWake"
		_ending_wake.text="……再睁开眼"
		_ending_wake.custom_minimum_size=Vector2(144,60)
		_ending_wake.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_ending_wake.pressed.connect(func() -> void: ending_wake_requested.emit())
		actions.add_child(_ending_wake)
		var back := Button.new()
		_ending_menu = back
		back.name = "EndingMenu"
		back.text = "回到主菜单"
		back.custom_minimum_size=Vector2(144,60)
		back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		back.pressed.connect(func() -> void:
			if _ending_return.is_valid(): _ending_return.call()
			else: death_menu_requested.emit())
		actions.add_child(back)
		_ending_backdrop = TextureRect.new()
		_ending_backdrop.name = "EndingBackdrop"
		_ending_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_ending_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_ending_backdrop.material = _memory_surface(.45,.024,false)
		_ending_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		$Root.add_child(_ending_backdrop)
		_ending_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		$Root.add_child(ending_panel)
		_ending_evidence.add_theme_color_override("font_color",UISkin.INK)

		ending_panel.visibility_changed.connect(_refresh_play_controls)
	_ending_return = on_return
	_ending_menu.text = "返回档案馆" if on_return.is_valid() else "回到菜单"
	_ending_art.texture = UIArt.memory("end:" + ending_id)
	_ending_art.visible = _ending_art.texture != null
	_ending_papers.set_evidence(evidence)
	_ending_title.text = title
	_ending_tag_text = tag
	_ending_tag.text = tag.trim_prefix("假") if tag.begins_with("假") else tag
	var count := int(evidence.has("ticket"))+int(evidence.has("sample"))
	var body_count := maxi(0,lines.size()-count)
	_ending_text.text = "\n".join(PackedStringArray(lines.slice(0,body_count)))
	_ending_evidence.text = "\n\n".join(PackedStringArray(lines.slice(body_count)))
	_ending_evidence.visible = not _ending_evidence.text.is_empty()
	_ending_meta.text = meta+("\n\n本局新达成\n"+"\n".join(achieved) if not achieved.is_empty() else "")
	_ending_elapsed = 0
	_ending_text.visible_characters = 0
	_ending_evidence.visible_characters = 0
	_ending_backdrop.texture = _card_texture if _card_memory == ending_id and _card_texture != null else _ending_art.texture
	_ending_backdrop.show()
	var matte := _ending_backdrop.material as ShaderMaterial
	var cold := tag.begins_with("假")
	matte.set_shader_parameter("grain",.06 if cold else .024)
	matte.set_shader_parameter("ink",Color("#0c0c0c") if cold else Color("#191919"))
	_ending_art.hide()
	if ending_id == "inception" and DisplayServer.get_name() != "headless": _start_card_top()
	_ending_results.visible = result_note == "rated"
	_ending_note.text = "调试局 · 不评级，不进通关记录" if result_note == "debug" else ""
	_ending_note.visible = result_note == "debug"
	_ending_wake.hide()
	_ending_scroll.stop_motion()
	_ending_scroll.scroll_vertical = 0
	ending_panel.visible = true
	_fit_ending.call_deferred()


func _fit_ending() -> void:
	if is_instance_valid(ending_panel):
		var body := _ending_scroll.get_child(0) as Control
		PanelLayout.fit(ending_panel,_ending_scroll,640,clampf(body.get_combined_minimum_size().y,110,446))


var _ending_menu: Button
var _ending_return: Callable
var _ending_results: Button
var _ending_note: Label
var _ending_wake: Button
var results_panel: ResultsPanel
var records_panel: RecordsPanel


func ensure_records(store: RunRecords, rooms: Dictionary) -> RecordsPanel:
	if records_panel == null:
		records_panel = RecordsPanel.new(store, rooms)
		_add_menu_sheet(records_panel)
	records_panel.records = store
	return records_panel


func show_records(store: RunRecords, rooms: Dictionary) -> RecordsPanel:
	ensure_records(store, rooms).open()
	return records_panel


func show_results(m: Dictionary, opts: Dictionary = {}) -> void:
	if results_panel == null:
		results_panel = ResultsPanel.new()
		results_panel.sound.connect(func(b: String) -> void: grade_sound.emit(b))
		_add_menu_sheet(results_panel)
	results_panel.open(m, opts)


func hide_results() -> void:
	if results_panel != null:
		results_panel.visible = false


func set_card_frame(id: String, texture: Texture2D) -> void:
	_card_memory = id
	_card_texture = texture


func remember_card_top(angle: float, fov: float) -> void:
	_card_top_angle = angle
	_card_top_fov = fov


func _start_card_top() -> void:
	if is_instance_valid(_card_film): return
	_card_film = SubViewport.new()
	var view := get_viewport().get_visible_rect().size
	_card_film.size = Vector2i((view * (640.0 / maxf(1.0,maxf(view.x,view.y)))).round()).max(Vector2i.ONE)
	_card_film.own_world_3d = true
	_card_film.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_ending_backdrop.add_child(_card_film)
	_card_cam = Camera3D.new()
	_card_cam.fov = _card_top_fov
	_card_film.add_child(_card_cam)
	_card_top = InceptionScene.new()
	_card_film.add_child(_card_top)
	_card_top.begin_card(_card_cam,_card_top_angle)
	_ending_backdrop.texture = _card_film.get_texture()


func _type_ending(delta: float) -> void:
	_ending_elapsed += delta
	var typed := floori(_ending_elapsed/.035)
	var n := _ending_text.text.length()
	var extra := _ending_evidence.text.length()
	_ending_text.visible_characters = mini(typed,n)
	_ending_evidence.visible_characters = clampi(typed-n,0,extra)
	if _ending_elapsed >= (n+extra)*.035+.5: _ending_tag.text = _ending_tag_text
	if is_instance_valid(_card_top): _card_top.turn_card_top(delta)


func _handle_ending_input(event: InputEvent) -> void:
	if not is_instance_valid(ending_panel) or not ending_panel.visible: return
	if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventScreenTouch and event.pressed) or event.is_action_pressed("ui_accept"):
		var done := (_ending_text.text.length()+_ending_evidence.text.length())*.035
		if _ending_elapsed < done:
			_ending_elapsed = done
			_type_ending(0)


func hide_ending() -> void:
	_ending_return = Callable()
	if is_instance_valid(_card_film):
		_card_film.queue_free()
		_card_film = null
		_card_top = null
	if is_instance_valid(_ending_backdrop):
		_ending_backdrop.hide()
		_ending_backdrop.texture = null
	_card_memory = ""
	_card_top_angle = 0.0
	_card_top_fov = 72.0
	_card_texture = null
	if ending_panel != null:
		ending_panel.visible = false


func hide_death() -> void:
	death_panel.visible = false
	_death_fade.visible = false


var _choice_timer_label: Label


## Seconds left of a timed choice ("超时随机选择"); 0 hides the line.
func show_choice_timer(seconds: float) -> void:
	if _choice_timer_label == null:
		_choice_timer_label = Label.new()
		_choice_timer_label.add_theme_color_override("font_color",UISkin.INK)
		_choice_arc=HudGlyph.new()
		_choice_arc.kind=HudGlyph.TIMER
		_choice_arc.size=Vector2(22,22)
		_choice_timer_label.add_child(_choice_arc)
		_choice_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_choice_text.get_parent().add_child(_choice_timer_label)
	_choice_timer_label.visible = seconds > 0.0
	_choice_arc.set_level(int(seconds<=3.0))
	_choice_arc.progress(clampf(seconds/10.0,0.0,1.0))
	_choice_timer_label.text = "剩余 %d 秒 · 超时随机选择" % int(ceil(seconds))


## The hurt flash (VisualState.hurt / flash): a red-white pulse that fades.
var _hurt_rect: ColorRect
var _hurt_level := 0.0
var _bolt_rect: ColorRect
var _bolt_level := 0.0


## Lightning (fx/weather.js): the screen whitens and fades in a third of a second.
func flash_light(strength: float) -> void:
	if _bolt_rect == null:
		_bolt_rect = ColorRect.new()
		_bolt_rect.name = "Lightning"
		_bolt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bolt_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bolt_rect.color = Color(0.85, 0.9, 1.0, 0.0)
		$Root.add_child(_bolt_rect)
		$Root.move_child(_bolt_rect, 0)
	_bolt_level = maxf(_bolt_level, clampf(strength, 0.0, 0.5))


## The camera flash (camera.js flashScreen): the whole screen whitens (0.85, or 0.18 with reduce-flash on) and fades.
var _cam_rect: ColorRect
var _cam_level := 0.0


func flash_screen(reduced: bool) -> void:
	if _cam_rect == null:
		_cam_rect = ColorRect.new()
		_cam_rect.name = "CameraFlash"
		_cam_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cam_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_cam_rect.color = Color(1, 1, 0.97, 0.0)
		$Root.add_child(_cam_rect)
	$Root.move_child(_cam_rect, $Root.get_child_count() - 1)
	_cam_level = 0.18 if reduced else 0.85


func bolt_level() -> float:
	return _bolt_level


func flash_hurt(strength: float) -> void:
	if _hurt_rect == null:
		_hurt_rect = ColorRect.new()
		_hurt_rect.name = "HurtFlash"
		_hurt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hurt_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_hurt_rect.color = Color(0.55, 0.05, 0.05, 0.0)
		$Root.add_child(_hurt_rect)
	_hurt_level = maxf(_hurt_level, clampf(strength, 0.0, 0.7))


var _choice_cancellable := true


func show_keypad(prompt: String) -> void:
	show_choice(prompt, [])
	_keypad_prompt = prompt
	access_digits = ""
	var pad := GridContainer.new()
	pad.columns = 4
	pad.add_theme_constant_override("h_separation", 8)
	pad.add_theme_constant_override("v_separation", 6)
	_choice_box.add_child(pad)
	for key: String in ["1","2","3","退格","4","5","6","0","7","8","9","确认"]:
		var b := Button.new()
		b.text = key
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 48
		if key=="确认": b.theme_type_variation = "PrimaryButton"
		b.pressed.connect(keypad_press.bind(key))
		pad.add_child(b)
	keypad_press("")
	_fit_choice()


func keypad_press(key: String) -> void:
	if _keypad_prompt.is_empty(): return
	if key == "确认":
		if access_digits.length() == 8: choice_selected.emit(0)
		return
	if key == "退格":
		access_digits = access_digits.left(maxi(0,access_digits.length()-1))
	elif key.length()==1 and key in "0123456789" and access_digits.length()<8:
		access_digits += key
	var shown := access_digits.rpad(8,"_")
	_choice_text.text = _keypad_prompt + "\n" + shown.left(4) + "    " + shown.right(4)


func show_choice(text: String, labels: Array, cancellable: bool = true, illustrations: Array = []) -> void:
	_keypad_prompt = ""
	glass.set_overlay(true)
	if notes_open(): notes_panel.hide()
	if is_instance_valid(map_panel): map_panel.hide()
	if is_instance_valid(selection_panel): selection_panel.hide()
	_choice_scroll.stop_motion()
	_paper_read = false
	if is_instance_valid(_paper_progress): _paper_progress.hide()
	_choice_cancellable = cancellable
	_choice_has_art = not illustrations.is_empty()
	for child in _choice_box.get_children():
		_choice_box.remove_child(child)
		child.queue_free()
	_choice_text.text = text
	for i in labels.size():
		var b := Button.new()
		b.text = "%d. %s" % [i + 1, labels[i]]
		if i==0: b.theme_type_variation = "PrimaryButton"
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size.y = 48
		if i < illustrations.size() and illustrations[i] is Texture2D:
			UIArt.button(b, illustrations[i], 108 if get_viewport().get_visible_rect().size.x >= 640 else 72)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.add_theme_constant_override("h_separation", 18)
			b.custom_minimum_size.y = 144
			b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.pressed.connect(choice_selected.emit.bind(i))
		_choice_box.add_child(b)
	_choice_cancel.visible = cancellable
	_choice_scroll.scroll_vertical = 0
	choice_panel.visible = true
	if _mode in ["menu", "pause"] and _choice_box.get_child_count() > 0:
		(_choice_box.get_child(0) as Button).grab_focus()
	_choice_refit = false
	_fit_choice()


## Gameplay choices keep their immediate responses; navigation stays outside the list.
func _fit_choice() -> void:
	var view := get_viewport().get_visible_rect().size
	choice_panel.custom_minimum_size.x = minf(840.0 if _choice_has_art else 560.0, view.x - 32.0)
	_choice_text.custom_minimum_size.x = choice_panel.custom_minimum_size.x - 24.0
	var want := 0.0
	for child in _choice_box.get_children():
		if not child.is_queued_for_deletion():
			want += (child as Control).get_combined_minimum_size().y + 4.0
	var footer := _choice_cancel.get_combined_minimum_size().y + 8.0 if _choice_cancel.visible else 0.0
	var room := maxf(64.0, view.y * 0.86 - _choice_text.get_combined_minimum_size().y - 40.0 - footer)
	_choice_scroll.custom_minimum_size.y = minf(want, room)
	var size := choice_panel.get_combined_minimum_size()
	choice_panel.offset_left = -size.x / 2.0
	choice_panel.offset_right = size.x / 2.0
	choice_panel.offset_top = -size.y / 2.0
	choice_panel.offset_bottom = size.y / 2.0
	if not _choice_refit:
		_choice_refit = true
		_refit_choice_later.call_deferred()


var _choice_refit := false
var _choice_has_art := false


## Wrapped labels know their height only after a layout pass: fit once more then.
func _refit_choice_later() -> void:
	await get_tree().process_frame
	_choice_refit = true
	if choice_panel.visible:
		_fit_choice()
	_choice_refit = false


func hide_choice() -> void:
	_keypad_prompt = ""
	glass.set_overlay(false)
	choice_panel.visible = false
	if is_instance_valid(selection_panel): selection_panel.hide()
	_paper_read = false
	if is_instance_valid(_paper_progress): _paper_progress.hide()


func choice_open() -> bool:
	return choice_panel != null and choice_panel.visible or is_instance_valid(selection_panel) and selection_panel.visible


func show_selection(title: String, mode: String, entries: Array) -> void:
	hide_choice()
	if not is_instance_valid(selection_panel):
		selection_panel = SelectionPanel.new()
		selection_panel.reduce_motion = reduce_motion
		_add_menu_sheet(selection_panel)
		selection_panel.confirmed.connect(choice_selected.emit)
		selection_panel.canceled.connect(_selection_canceled)
	selection_panel.open(title, mode, entries)


func _selection_canceled() -> void:
	choice_selected.emit(-1)
	_restore_menu_focus.call_deferred()


func _restore_menu_focus() -> void:
	if _mode != "menu" or choice_open(): return
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null or not focused.is_visible_in_tree():
		menu_screen.focus_default()


func set_lift_close(visible_now: bool) -> void:
	if lift_close_button.visible != visible_now:
		lift_close_button.visible = visible_now


func _unhandled_key_input(event: InputEvent) -> void:
	if is_instance_valid(selection_panel) and selection_panel.visible: return
	if hud.is_visible_in_tree() and not bag_open() and not event.is_echo() and event.is_action_pressed("toggle_hud"):
		_set_hud_hidden(not _hud_hidden)
		get_viewport().set_input_as_handled()
		return
	if _mode == "play" and event.is_action_pressed("tasks") and not event.is_echo():
		_toggle_tasks()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if is_instance_valid(_layout_editor):
			_layout_editor.queue_free()
			get_viewport().set_input_as_handled()
			return
		if settings_panel != null and settings_panel.visible:
			settings_panel.dismiss()
			get_viewport().set_input_as_handled()
			return
		if bag_open():
			if is_instance_valid(_bag_transfer_panel):
				_close_bag_transfer()
				get_viewport().set_input_as_handled()
				return
			bag_closed.emit()
			get_viewport().set_input_as_handled()
			return
		if notes_open():
			notes_panel.dismiss()
			get_viewport().set_input_as_handled()
			return
		if is_instance_valid(map_panel) and map_panel.visible:
			_close_map()
			get_viewport().set_input_as_handled()
			return
	if not choice_open() or not event is InputEventKey or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).physical_keycode
	if not _keypad_prompt.is_empty() and key != KEY_ESCAPE:
		if key >= KEY_0 and key <= KEY_9: keypad_press(str(key-KEY_0))
		elif key >= KEY_KP_0 and key <= KEY_KP_9: keypad_press(str(key-KEY_KP_0))
		elif key in [KEY_ENTER,KEY_KP_ENTER]: keypad_press("确认")
		elif key == KEY_BACKSPACE: keypad_press("退格")
		get_viewport().set_input_as_handled()
		return
	if _paper_read and key in [KEY_E,KEY_ENTER,KEY_KP_ENTER]:
		choice_selected.emit(0)
		get_viewport().set_input_as_handled()
	elif key >= KEY_1 and key <= KEY_9:
		var index := key - KEY_1
		if index < _choice_box.get_child_count():
			choice_selected.emit(index)
			get_viewport().set_input_as_handled()
	elif key == KEY_ESCAPE and _choice_cancellable:
		choice_selected.emit(-1)
		get_viewport().set_input_as_handled()


func set_touch_enabled(value: bool) -> void:
	_touch_enabled = value
	if is_instance_valid(menu_screen): menu_screen.set_touch(value)
	%TouchToggle.set_pressed_no_signal(value)
	_refresh_play_controls()
	clear_touch()
	if is_inside_tree():
		_update_orient_hint()
		_refit_touch()


func touch_enabled() -> bool:
	return _touch_enabled


func movement_touch() -> Vector2:
	return stick._value if _touch_enabled and touch_controls.is_visible_in_tree() else Vector2.ZERO


signal drive_reply_requested
signal branch_abandon_requested

var _branch_jump: TouchActionButton
var _branch_exit: Button
var _branch_jump_on := false


func set_branch_controls(active: bool, can_jump: bool) -> void:
	if not active and not is_instance_valid(_branch_exit): return
	if not is_instance_valid(_branch_exit):
		_branch_exit = Button.new()
		_branch_exit.text = "放弃挑战"
		_branch_exit.focus_mode = Control.FOCUS_NONE
		hud.add_child(_branch_exit)
		_branch_exit.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_branch_exit.offset_left = -190.0
		_branch_exit.offset_right = -95.0
		_branch_exit.offset_top = 28.0
		_branch_exit.offset_bottom = 59.0
		_branch_exit.pressed.connect(func() -> void: branch_abandon_requested.emit())
		_branch_jump = TouchActionButton.new()
		_branch_jump.text = "跳跃"
		_branch_jump.focus_mode = Control.FOCUS_NONE
		_branch_jump.theme_type_variation = "TouchButton"
		touch_controls.add_child(_branch_jump)
		_branch_jump.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		_branch_jump.offset_left = -210.0
		_branch_jump.offset_right = -132.0
		_branch_jump.offset_top = -114.0
		_branch_jump.offset_bottom = -48.0
		_branch_jump.button_down.connect(func() -> void: _branch_jump_on = true)
		_branch_jump.button_up.connect(func() -> void: _branch_jump_on = false)
	_branch_exit.visible = active
	_branch_jump.visible = active and can_jump and _touch_enabled
	if not _branch_jump.visible: _branch_jump_on = false


func branch_jump_held() -> bool:
	return _branch_jump_on and is_instance_valid(_branch_jump) and _branch_jump.is_visible_in_tree()

var _drive_label: Label
var _drive_reply: TouchActionButton
var _drive_mode := ""
var _drive_pedals: HBoxContainer
var _drive_gas := false
var _drive_brake := false


func set_drive_controls(mode: String) -> void:
	if _drive_mode == mode: return
	if mode == "driver" and not is_instance_valid(_drive_pedals):
		_drive_pedals = HBoxContainer.new()
		_drive_pedals.name = "DrivePedals"
		_drive_pedals.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		_drive_pedals.offset_left = -24
		_drive_pedals.offset_right = -24
		_drive_pedals.offset_top = -24
		_drive_pedals.offset_bottom = -24
		_drive_pedals.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_drive_pedals.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_drive_pedals.add_theme_constant_override("separation", 14)
		touch_controls.add_child(_drive_pedals)
		for spec: Array in [["Brake", "刹车"], ["Accelerate", "油门"]]:
			var pedal := TouchActionButton.new()
			pedal.name = spec[0]
			pedal.text = spec[1]
			pedal.custom_minimum_size = Vector2(94, 74)
			pedal.theme_type_variation = "TouchButton"
			pedal.focus_mode = Control.FOCUS_NONE
			if spec[0] == "Accelerate":
				pedal.button_down.connect(func() -> void: _drive_gas = true)
				pedal.button_up.connect(func() -> void: _drive_gas = false)
			else:
				pedal.button_down.connect(func() -> void: _drive_brake = true)
				pedal.button_up.connect(func() -> void: _drive_brake = false)
			pedal.style_symbol("brake" if spec[0] == "Brake" else "accelerate")
			pedal.custom_minimum_size = Vector2(94, 74)
			_drive_pedals.add_child(pedal)
	_drive_mode = mode
	if mode.is_empty(): show_drive_incident("", false)
	_refresh_play_controls()
	_refit_touch()


func show_drive_incident(message: String, reply: bool) -> void:
	if message.is_empty() and not is_instance_valid(_drive_label): return
	if not is_instance_valid(_drive_label):
		var prompt := VBoxContainer.new()
		hud.add_child(prompt)
		prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		prompt.offset_left = -265.0
		prompt.offset_top = -225.0
		prompt.offset_right = 265.0
		prompt.offset_bottom = -126.0
		prompt.alignment = BoxContainer.ALIGNMENT_CENTER
		prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_drive_label = Label.new()
		_drive_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_drive_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_drive_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_drive_label.add_theme_color_override("font_outline_color", Color("#0b0909"))
		_drive_label.add_theme_constant_override("outline_size", 9)
		_drive_label.add_theme_font_size_override("font_size", 23)
		prompt.add_child(_drive_label)
		_drive_reply = TouchActionButton.new()
		_drive_reply.text = "应答"
		_drive_reply.theme_type_variation = "TouchButton"
		_drive_reply.custom_minimum_size = Vector2(124, 52)
		_drive_reply.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_drive_reply.pressed.connect(func() -> void: drive_reply_requested.emit())
		prompt.add_child(_drive_reply)
	_drive_label.text = message.replace("（E）", "（%s）" % interact_key) if not _touch_enabled else message.replace("（E）", "")
	_drive_label.visible = not message.is_empty()
	_drive_reply.visible = reply and _touch_enabled


func drive_touch() -> Vector2:
	if _drive_mode != "driver" or not touch_controls.is_visible_in_tree(): return Vector2.ZERO
	var axis := movement_touch()
	axis.y = 1.0 if _drive_brake else (-1.0 if _drive_gas else axis.y)
	return axis


func set_paper_flight(on: bool) -> void:
	if on==_paper_flying: return
	_paper_flying = on
	clear_touch()
	if on and not is_instance_valid(_paper_pad):
		_paper_pad = PaperFlightPad.new()
		$Root.add_child(_paper_pad)
		_paper_pad.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_paper_pad.offset_left = -128
		_paper_pad.offset_right = 128
		_paper_pad.offset_top = -82
		_paper_pad.offset_bottom = -30
	_refresh_play_controls()


func _refresh_play_controls() -> void:
	var ending_open := is_instance_valid(ending_panel) and ending_panel.visible
	var playing := _mode == "play" and not _cut_active and not ending_open
	hud.visible = playing
	touch_controls.visible = playing and _touch_enabled and not _paper_flying and _drive_mode != "passenger" and not bag_open()
	look_pad.visible = _drive_mode.is_empty()
	for id: String in TouchLayout.IDS:
		if id not in TOP_TOUCH_IDS and id != "stick":
			touch_control(id).visible = _drive_mode.is_empty()
	touch_control("map").visible = _drive_mode.is_empty() and not bag_open()
	%PauseButton.visible = playing
	_update_guidance()
	if is_instance_valid(_drive_pedals): _drive_pedals.visible = _drive_mode == "driver"
	if is_instance_valid(_paper_pad): _paper_pad.visible = playing and _touch_enabled and _paper_flying


func paper_directions() -> Dictionary:
	return _paper_pad.value() if is_instance_valid(_paper_pad) and _paper_pad.is_visible_in_tree() else {}


func show_paper_time(seconds: float, total_seconds: float = PaperPlaneModule.READ) -> void:
	_paper_read = true
	if is_instance_valid(_choice_timer_label): _choice_timer_label.hide()
	if not is_instance_valid(_paper_progress):
		_paper_progress = ProgressBar.new()
		_paper_progress.show_percentage = false
		_paper_progress.custom_minimum_size.y = 12
		_choice_text.get_parent().add_child(_paper_progress)
	_paper_progress.max_value = total_seconds
	_paper_progress.value = maxf(seconds,0)
	_paper_progress.show()


func clear_touch(keep_sprint: bool = false) -> void:
	_drive_gas = false
	_drive_brake = false
	stick.clear()
	look_pad.clear()
	_touch_run_started = -1
	_touch_run_tap = false
	for button: Node in touch_controls.find_children("*", "TouchActionButton", true, false):
		button.cancel_touch()
	for id: String in TOP_TOUCH_IDS:
		(touch_control(id) as TouchActionButton).cancel_touch()
	if not keep_sprint or not _touch_run_latched:
		_request_touch_sprint(false)
	if is_instance_valid(_paper_pad): _paper_pad.clear()


var _sprint_available := true
var _touch_sprint_mode := GameSettings.SprintMode.TOGGLE
var _touch_run_started := -1
var _touch_run_latched := false
var _touch_run_tap := false
const MIXED_SPRINT_TAP_MS := 250


func set_touch_sprint_mode(mode: int) -> void:
	if _touch_sprint_mode == mode: return
	_touch_sprint_mode = mode
	clear_touch()


func _start_touch_sprint() -> void:
	_touch_run_started = Time.get_ticks_msec()
	_touch_run_tap = false
	if _touch_sprint_mode != GameSettings.SprintMode.TOGGLE:
		_request_touch_sprint(true)


func _finish_touch_sprint() -> void:
	if _touch_run_started < 0: return
	_touch_run_tap = _touch_sprint_mode == GameSettings.SprintMode.TOGGLE or (
		_touch_sprint_mode == GameSettings.SprintMode.MIXED and Time.get_ticks_msec() - _touch_run_started < MIXED_SPRINT_TAP_MS)
	_touch_run_started = -1
	if _touch_sprint_mode != GameSettings.SprintMode.TOGGLE:
		_request_touch_sprint(_touch_run_latched)


func _tap_touch_sprint() -> void:
	if _touch_run_tap:
		_touch_run_latched = not _touch_run_latched
		_touch_run_tap = false
	_request_touch_sprint(_touch_run_latched or (_touch_run_started >= 0 and _touch_sprint_mode != GameSettings.SprintMode.TOGGLE))


func _request_touch_sprint(value: bool) -> void:
	show_touch_sprint(value)
	touch_sprint.emit(value)


func show_touch_sprint(value: bool) -> void:
	if not value:
		_touch_run_latched = false
		if _touch_run_started >= 0:
			_touch_run_started = -1
			_touch_run_tap = false
	%TouchSprint.set_pressed_no_signal(value)
	_update_sprint_label()


func show_sprint_available(value: bool) -> void:
	_sprint_available = value
	_update_sprint_label()


func _update_sprint_label() -> void:
	%TouchSprint.exhausted=not _sprint_available
	%TouchSprint.queue_redraw()
	%TouchSprint.text = "奔跑：关" if not %TouchSprint.button_pressed else ("奔跑：开" if _sprint_available else "暂不能跑")
	%TouchSprint.tooltip_text = %TouchSprint.text
	%TouchSprint.accessibility_name = %TouchSprint.text


func set_mode(mode: String) -> void:
	if mode != "play": step_crossing("", 0.0)
	glass.set_mode(mode)
	var changed := _mode != mode
	if changed:
		_clear_captions()
		show_notice("")
		_map_generation += 1
		_tasks_expanded = false
		for panel in [map_panel,notes_panel,_import_panel,settings_panel,records_panel,results_panel]:
			if is_instance_valid(panel): panel.hide()
	_mode = mode
	_sync_world_sheets()
	if _sense != null:
		_sense.visible = mode != "menu"
	if ach_panel != null:
		ach_panel.visible = false
	if mode != "play":
		hide_terminal()
	menu.visible = mode == "menu"
	pause_panel.visible = mode == "pause"
	_sync_menu_sheets()
	_refresh_play_controls()
	clear_touch()
	if is_instance_valid(menu_preview):
		if mode == "menu":
			menu_preview.begin_load()
		else:
			menu_preview.release()
	if mode != "menu" and is_instance_valid(menu_wake):
		menu_wake.finish()
	if mode == "menu":
		_set_hud_hidden(false)
		_enter_menu(changed)
	elif mode == "pause":
		pause_screen.set_context("单人游戏")
		pause_screen.set_run_status(_status_line.text if _status_on else _location, _clock_text)
		if changed: pause_screen.reveal(reduce_motion)
		%Resume.grab_focus()
	else:
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null:
			focused.release_focus()


func set_save_available(available: bool) -> void:
	%LoadGame.disabled = not available
	%Reload.disabled = not available
	menu_screen.set_save_available(available)


var _caption_stack: VBoxContainer
var _sound_caption: Label
var _player_caption: Label
var _sound_level := 1
var _sound_seconds := 0.0
var _player_seconds := 0.0
var _last_notice := ""


func _build_captions() -> void:
	_caption_stack = VBoxContainer.new()
	_caption_stack.name = "GameplayCaptions"
	_caption_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption_stack.alignment = BoxContainer.ALIGNMENT_END
	_caption_stack.add_theme_constant_override("separation", 3)
	$Root.add_child(_caption_stack)
	_caption_stack.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_caption_stack.anchor_left = 0.28
	_caption_stack.anchor_right = 0.72
	_caption_stack.offset_top = -118.0
	_caption_stack.offset_bottom = -58.0
	_caption_stack.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_sound_caption = _caption_label("AtmosSoundCaption", 21)
	_player_caption = _caption_label("PlayerCaption", 23)


func _caption_label(id: String, font_size: int) -> Label:
	var label := Label.new()
	label.name = id
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	_style_hud_text(label)
	_caption_stack.add_child(label)
	label.hide()
	return label


func _clear_captions() -> void:
	_sound_seconds = 0.0
	_player_seconds = 0.0
	_sound_caption.hide()
	_player_caption.hide()


func show_sound_caption(line: String) -> void:
	if _sound_level == 0 or _mode != "play" or _cut_active or opening_on() or line.is_empty(): return
	_sound_caption.text = "（" + line.strip_edges().trim_prefix("［").trim_suffix("］").trim_prefix("（").trim_suffix("）") + "）"
	_sound_caption.show()
	_sound_seconds = 2.0


func show_notice(text: String) -> void:
	_last_notice = text
	if bag_open() and not text.is_empty():
		_bag_hint.text = text
		return
	if _mode == "play" and not _cut_active and not opening_on() and text.begins_with("我："):
		%Toast.hide()
		_toast_seconds = 0.0
		_player_caption.text = text
		_player_caption.show()
		_player_seconds = 6.0
		return
	if text.is_empty():
		_player_caption.hide()
		_player_seconds = 0.0
	%Toast.text = text
	%Toast.visible = not text.is_empty()
	%Toast.modulate.a = 1.0
	_toast_seconds = 6.0
	_fit_toast()


## Leave a notice clear of the task text and the touch stick.
func _fit_toast() -> void:
	var toast := %Toast as Label
	if toast.theme_type_variation != "HudPill":
		toast.theme_type_variation = "HudPill"
		toast.anchor_left = 0.0
		toast.anchor_right = 0.0
		toast.anchor_top = 1.0
		toast.anchor_bottom = 1.0
		toast.max_lines_visible = 3
		toast.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
		toast.grow_vertical = Control.GROW_DIRECTION_END
		toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_style_hud_text(toast)
	if toast.text.is_empty():
		return
	var screen := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(960, 540)
	var font := toast.get_theme_font("font")
	var font_size := toast.get_theme_font_size("font_size")
	var margins := toast.get_theme_stylebox("normal").get_minimum_size().x
	var width := 0.0
	for line: String in toast.text.split("\n"):
		width = maxf(width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	width = minf(ceilf(width + margins + 2.0), screen.x * 0.62)
	var center := 0.0
	var left := 20.0
	if _guidance.is_visible_in_tree() and _guidance.get_rect().end.y > screen.y-88:
		left = maxf(left, _guidance.get_rect().end.x + 8.0)
		width = minf(width, screen.x - left - 20.0)
	# An autowrapped label has almost no minimum width of its own: pin the width, the height follows the text.
	toast.custom_minimum_size = Vector2(width, 0.0)
	toast.offset_left = left - center
	toast.offset_right = left + width - center
	var bottom:=20.0
	if _touch_enabled and stick.is_visible_in_tree(): bottom=maxf(bottom,screen.y-stick.position.y+8.0)
	var lines:=clampi(toast.get_line_count(),1,3)
	toast.offset_bottom=-bottom
	toast.offset_top=-bottom-lines*toast.get_line_height()-16.0


func toast_text() -> String:
	return _last_notice


func show_prompt(text: String, reading: bool = false) -> void:
	var anchor := 0.83 if reading else 0.60
	%Prompt.anchor_top = anchor
	%Prompt.anchor_bottom = anchor
	%Prompt.text = ("交互 · " if _touch_enabled else interact_key + " · ") + text if not text.is_empty() else ""
	%Prompt.visible = not text.is_empty()
	var cross := hud.get_node("Crosshair") as Label
	cross.text = "◦" if not text.is_empty() else "·"
	cross.add_theme_color_override("font_color", Color(1, 1, 1, 0.92) if not text.is_empty() else Color(1, 1, 1, 0.6))


var _location := ""
var _clock_text := ""
var _status_line: Label
var _stamina: ProgressBar
var _status_on := false
var bag_panel: PanelContainer
var _bag_list: BackpackGrid
var _bag_scroll: TouchScroll
var _search_ring: ProgressBar
var _hot_label: Label
var _hot_icons: HBoxContainer
var _hot_art: Array[TextureRect] = []


func show_location(text: String) -> void:
	_location = text
	if not _status_on: show_runtime(0)


## In-world time is only as precise as the player's watch; developer elapsed time stays in its panel.
var speedrun_text := ""


func show_runtime(_seconds: float) -> void:
	var shown := _clock_text if _status_on else _location
	%Runtime.text = shown + (" · 速通 " + speedrun_text if speedrun_text != "" else "")
	%Runtime.visible = not %Runtime.text.is_empty()
	_status_card.visible = _status_line.visible or %Runtime.visible or _guidance.visible
