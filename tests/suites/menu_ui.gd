extends "res://tests/support/test_suite.gd"


func test_menus() -> void:
	var original_size := root.size
	var original_scale := root.content_scale_size
	var ui: GameUI = preload("res://game/presentation/ui/game_ui.tscn").instantiate()
	root.add_child(ui)
	await _frames(4)
	var hits := {}
	for id: String in ["new_requested","new_hard_requested","load_requested","settings_requested","achievements_requested","archive_requested","records_requested","speedrun_requested","dlc_requested","fullscreen_requested","debug_requested","resume_requested","save_requested","menu_requested"]:
		hits[id] = 0
		ui.connect(id,func() -> void: hits[id] += 1)
	hits["notes_requested"] = 0
	hits["map_requested"] = 0
	ui.notes_requested.connect(func(_q: String) -> void: hits.notes_requested += 1)
	ui.map_requested.connect(func(_q: String) -> void: hits.map_requested += 1)
	var main := {"NewGame":"new_requested","HardGame":"new_hard_requested","LoadGame":"load_requested","SettingsMenu":"settings_requested","Achievements":"achievements_requested","Archive":"archive_requested","RecordsMenu":"records_requested","Speedrun":"speedrun_requested","DlcMenu":"dlc_requested","FullscreenMenu":"fullscreen_requested","DebugTools":"debug_requested"}
	var pause := {"Resume":"resume_requested","Save":"save_requested","Reload":"load_requested","BackToMenu":"menu_requested","SettingsPause":"settings_requested","NotesPause":"notes_requested","MapPause":"map_requested","DlcMenu":"dlc_requested","FullscreenPause":"fullscreen_requested","DebugTools":"debug_requested"}
	for resolution: Vector2i in [Vector2i(960,540),Vector2i(1280,800),Vector2i(2340,1080),Vector2i(2520,1080)]:
		root.size = resolution
		for scale: int in [100,150]:
			ui.apply_text_scale(scale)
			for mode: String in ["menu","pause"]:
				ui.set_mode(mode)
				ui.set_save_available(true)
				await _frames(6)
				var side: SideMenu = ui.menu_screen
				var pause_screen: MenuScreen = ui.pause_screen
				var specs: Dictionary = main if mode == "menu" else pause
				var bounds := root.get_visible_rect()
				if mode == "menu":
					check(side.state in ["opening", "open"], "the side menu opens by itself at %s %d%%" % [resolution,scale])
					side.open_now()
					await _frames(3)
					check(bounds.encloses(side.content.get_global_rect()) and side.panel_rect().size.x <= bounds.size.x * 0.63 + 1.0, "side menu panel fits %s at %d%% text and leaves the campus visible" % [resolution,scale])
				else:
					check(bounds.encloses(pause_screen._card.get_global_rect()), "pause menu fits %s at %d%% text" % [resolution,scale])
				var screen: Control = side if mode == "menu" else pause_screen
				var scroll: ScrollContainer = side.scroll if mode == "menu" else pause_screen.scroll
				for id: String in specs:
					var button := screen.find_child(id,true,false) as Button
					if mode == "menu" and button != null: side.reveal(button)
					await _frames(3)
					check(button != null and button.is_visible_in_tree(), "menu retains %s" % id)
					if button == null: continue
					if scroll.is_ancestor_of(button): scroll.ensure_control_visible(button)
					await _frames(3)
					check(bounds.encloses(button.get_global_rect()) and button.size.y >= 44, "%s stays reachable with a touch target" % id)
					if resolution == Vector2i(960,540):
						var before := int(hits[specs[id]])
						await _tap(button)
						check(int(hits[specs[id]]) == before+1, "real touch invokes %s exactly once" % id)
				if mode == "pause":
					var sticky := pause_screen.find_child("Resume",true,false) as Control
					check(not pause_screen.scroll.is_ancestor_of(sticky), "primary action stays outside menu scroll")
	ui.set_mode("menu")
	ui.set_save_available(false)
	check(ui.get_node("%LoadGame").disabled and side_start_visible(ui), "empty profile shows the Start submenu entry and disables Continue")
	ui.set_fullscreen(true)
	check(ui.menu_screen.find_child("FullscreenMenu",true,false).text == "退出全屏", "menu describes the available fullscreen action")
	ui.apply_text_scale(100)
	ui.menu_screen.reveal(ui.menu_screen.find_child("ImportMenu",true,false))
	await _frames(3)
	await _tap(ui.menu_screen.find_child("ImportMenu",true,false))
	check(ui._import_panel.visible, "old-save import is reachable from the reorganized menu")
	# FIX-11 preserves the real menu for the blur pass but isolates its input.
	var under := ui.menu_screen.find_child("ImportMenu", true, false) as Button
	check(ui.menu_screen.is_visible_in_tree() and ui._sheet_shade.is_visible_in_tree()
		and ui._sheet_shade.get_index() + 1 == ui._import_panel.get_index()
		and under.get_focus_mode_with_override() == Control.FOCUS_NONE
		and under.get_mouse_filter_with_override() == Control.MOUSE_FILTER_IGNORE,
		"the import sheet covers the rendered title and disables both pointer and keyboard input underneath")
	ui._import_panel.hide()
	check(ui.menu_screen.is_visible_in_tree() and not ui._sheet_shade.visible
		and under.get_focus_mode_with_override() != Control.FOCUS_NONE
		and under.get_mouse_filter_with_override() != Control.MOUSE_FILTER_IGNORE,
		"closing the sheet restores the current menu page and its input")
	ui.show_list("档案",[{"id":"first","text":"一个回忆","memo":"条目说明","on":true,"action":func() -> void: pass}])
	await _frames(4)
	ui.focus_list_entry("first")
	check(root.gui_get_focus_owner().get_meta("entry_id","") == "first", "archive return restores focus inside an entry card")
	await _nested_sheets(ui)
	ui.queue_free()
	await _frames(3)
	root.size = original_size
	root.content_scale_size = original_scale


func _nested_sheets(ui: GameUI) -> void:
	ui.set_mode("play")
	var scroll := TouchScroll.new()
	scroll.size = Vector2(220, 100)
	var first := Button.new()
	first.custom_minimum_size.y = 600
	scroll.add_child(first)
	var bottom := Control.new()
	bottom.add_child(scroll)
	ui.add_world_sheet(bottom)
	await _frames(3)
	first.grab_focus()
	scroll.scroll_vertical = 120
	scroll._finger = 2
	var middle := Button.new()
	ui.add_world_sheet(middle)
	check(scroll._finger == -1 and first.get_focus_mode_with_override() == Control.FOCUS_NONE,
		"covering a scrolling page cancels its live finger and prevents keyboard input")
	middle.grab_focus()
	var top := Button.new()
	ui.add_world_sheet(top)
	top.grab_focus()
	scroll.scroll_vertical = 0
	check(ui._world_blur.visible and ui._world_blur.get_index() + 1 == top.get_index()
		and not ui._world_shade.visible and middle.get_mouse_filter_with_override() == Control.MOUSE_FILTER_IGNORE,
		"one blur pass sits below the third sheet while both lower layers ignore input")
	top.hide()
	check(root.gui_get_focus_owner() == middle and ui._world_blur.visible, "closing the third sheet restores only the second")
	middle.queue_free()
	await _frames(3)
	check(root.gui_get_focus_owner() == first and scroll.scroll_vertical == 120 and not ui._world_blur.visible,
		"removing a visible sheet restores original scroll, touch and focus")
	bottom.hide()


func test_pause_layout() -> void:
	var original_size := root.size
	var original_scale := root.content_scale_size
	var ui: GameUI = preload("res://game/presentation/ui/game_ui.tscn").instantiate()
	ui.fullscreen_toggle_allowed = false
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	root.size = Vector2i(1280, 591)
	root.add_child(ui)
	ui.set_touch_enabled(true)
	var screen := ui.pause_screen
	var resume := ui.get_node("%Resume") as Button
	var back := ui.get_node("%BackToMenu") as Button
	var taps := {"resume": 0, "back": 0}
	ui.resume_requested.connect(func() -> void: taps.resume += 1)
	ui.menu_requested.connect(func() -> void: taps.back += 1)
	var talent := TalentModule.new()
	for text_scale: int in [100, 150]:
		ui.set_mode("play")
		root.size = Vector2i(1280, 591) if text_scale == 100 else Vector2i(844, 390)
		ui.apply_text_scale(text_scale)
		await _frames(4)
		ui.show_status("武大附中 · 教学楼 1F", "第 4 节 · 可探索，留意巡察", "normal", "时间不明")
		talent.pick("tech" if text_scale == 100 else "code")
		paused = true
		ui.set_mode("pause")
		ui.show_pause_detail(talent.pause_text())
		await _frames(6)
		var bounds := root.get_visible_rect()
		var card := screen._card.get_global_rect()
		check(bounds.encloses(card), "pause card stays within the short landscape viewport at %d%%" % text_scale)
		check(bounds.encloses(screen._overview.get_global_rect()), "pause overview stays inside the viewport at %d%%" % text_scale)
		check(card.end.x <= screen.description.get_global_rect().position.x, "the left pause actions remain clear of the talent details at %d%%" % text_scale)
		if text_scale == 150:
			ui.show_pause_detail((talent.pause_text() + "\n").repeat(8))
			await _frames(3)
			var bar := screen._overview.get_v_scroll_bar()
			check(bar.visible and bar.max_value > bar.page, "overflowing talent text scrolls inside the pause overview")
			screen._overview.scroll_vertical = ceili(bar.max_value)
			await _frames(2)
			check(screen.description.get_global_rect().end.y <= screen._overview.get_global_rect().end.y + 1,
				"the final line of large talent text can be reached")
		for button: Button in [resume, back]:
			check(card.encloses(button.get_global_rect()) and bounds.encloses(button.get_global_rect()), "%s is fully visible at %d%%" % [button.name, text_scale])
			check(not screen.scroll.is_ancestor_of(button), "%s stays outside the scrollable actions" % button.name)
		var before := taps.duplicate()
		await _tap(resume)
		await _tap(back)
		check(taps.resume == before.resume + 1 and taps.back == before.back + 1, "both pause shortcuts respond to touch at %d%%" % text_scale)
		paused = false
	ui.queue_free()
	await _frames(3)
	root.size = original_size
	root.content_scale_size = original_scale


func test_launch_defaults() -> void:
	check(ProjectSettings.get_setting("display/window/handheld/orientation") == DisplayServer.SCREEN_SENSOR_LANDSCAPE, "Android export starts in landscape before the scene runs")
	check(ProjectSettings.get_setting("display/window/size/mode") == DisplayServer.WINDOW_MODE_WINDOWED, "desktop launch defaults to windowed")
	check(ProjectSettings.get_setting("display/window/size/mode.android") == DisplayServer.WINDOW_MODE_FULLSCREEN, "Android launch is fullscreen before scene initialization")
	check(ProjectSettings.get_setting("display/display_server/driver.linuxbsd") == "wayland", "Linux prefers native Wayland")
	var settings := GameSettings.new(_test_path.get_base_dir()+"/launch-settings.json")
	settings.load_file()
	check(settings.get_int("full_screen") == 0, "fresh desktop profiles default to windowed")
	settings.set_value("full_screen",1)
	settings.save_file()
	var restored := GameSettings.new(settings.path)
	restored.load_file()
	check(restored.get_int("full_screen") == 1, "an explicit saved desktop fullscreen preference is retained")
	settings.set_value("full_screen",0)
	settings.save_file()
	var android := GameSettings.new(settings.path,"Android")
	android.load_file(true)
	check(android.get_int("full_screen") == 1 and android.values.full_screen == 1, "Android ignores a saved windowed preference")
	check(android.set_value("full_screen",0) == 1, "Android rejects fullscreen-off requests, including launch flags")
	android.save_file()
	android.load_file(true)
	check(android.get_int("full_screen") == 1, "Android persists its fullscreen policy")
	var fresh := GameSettings.new(settings.path+"-fresh","Android")
	fresh.load_file(true)
	check(fresh.get_int("full_screen") == 1, "fresh Android profiles are fullscreen")
	check(not GameSettings.can_toggle_fullscreen("Android") and not GameSettings.can_toggle_fullscreen("iOS") and GameSettings.can_toggle_fullscreen("Windows") and GameSettings.can_toggle_fullscreen("Linux"), "phones lock fullscreen and desktop platforms retain their window controls")


func test_android_fullscreen_ui() -> void:
	var ui: GameUI = preload("res://game/presentation/ui/game_ui.tscn").instantiate()
	ui.fullscreen_toggle_allowed = false
	root.add_child(ui)
	for mode: String in ["menu","pause"]:
		ui.set_mode(mode)
		ui.set_fullscreen(true)
		await _frames(2)
		var screen: Control = ui.menu_screen if mode == "menu" else ui.pause_screen
		var button := screen.find_child("Fullscreen*",true,false) as Button
		check(not button.is_visible_in_tree() and button.disabled, "Android %s hides and disables fullscreen action" % mode)
		ui.show_settings(GameSettings.new("user://unused","Android").values)
		check(not ui.settings_panel.controls.has("full_screen") and ui.settings_panel.find_child("O_full_screen",true,false) == null, "Android settings contain no fullscreen switch")
		check(ui.settings_panel.controls.has("quality") and ui.settings_panel.controls.has("auto_land"), "Android keeps quality and landscape controls")
		ui.settings_panel.dismiss()
	ui.queue_free()
	await _frames(3)


func test_devices() -> void:
	var original_size := root.size
	var original_scale := root.content_scale_size
	var ui: GameUI = preload("res://game/presentation/ui/game_ui.tscn").instantiate()
	root.add_child(ui)
	ui.set_mode("play")
	var phone := PhonePanel.new()
	ui.get_node("Root").add_child(phone)
	var snake := SnakePanel.new()
	ui.get_node("Root").add_child(snake)
	var taps := {"phone":0,"snake":0,"page":""}
	phone.closed.connect(func() -> void: taps.phone += 1)
	phone.app_selected.connect(func(id: String) -> void: taps.page = id)
	snake.closed.connect(func() -> void: taps.snake += 1)
	for resolution: Vector2i in [Vector2i(960,540),Vector2i(1280,800)]:
		root.size = resolution
		for scale: int in [100,150]:
			ui.apply_text_scale(scale)
			phone.show()
			for page: String in ["home","camera","plane"]:
				phone.select(page,"test","开始操作",false)
				phone.copy.text = "当前连接与调查记录。".repeat(40)
				await _frames(6)
				check(root.get_visible_rect().encloses(phone.get_global_rect()), "phone %s fits landscape with %d%% text" % [page,scale])
				check(root.get_visible_rect().encloses(phone.find_child("PhoneClose",true,false).get_global_rect()), "phone close stays outside scroll")
			phone._nav_scroll.ensure_control_visible(phone.app_buttons.camera)
			await _tap(phone.app_buttons.camera)
			check(taps.page == "camera", "phone app navigation works inside its scroll area")
			var before := int(taps.phone)
			await _tap(phone.find_child("PhoneClose",true,false))
			check(int(taps.phone) == before+1, "phone closes with one touch")
			phone.hide()
			snake.show()
			snake.hint.text = "方向键或在画面上滑动转向 · 点「离开」退出 · 玩一会儿，缓口气"
			await _frames(6)
			check(root.get_visible_rect().encloses(snake.get_global_rect()), "snake board and controls fit landscape at %d%% text" % scale)
			before = int(taps.snake)
			await _tap(snake.find_child("SnakeClose",true,false))
			check(int(taps.snake) == before+1, "snake exit remains touchable")
			snake.hide()
	ui.queue_free()
	await _frames(3)
	root.size = original_size
	root.content_scale_size = original_scale


func side_start_visible(ui: GameUI) -> bool:
	return ui.menu_screen.find_child("StartMenu", true, false).is_visible_in_tree()
