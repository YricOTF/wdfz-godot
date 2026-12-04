extends "res://tests/support/test_suite.gd"
## The settings are local. The suite exercises the same controls and state as a real session.
const INTERFACE := preload("res://game/presentation/ui/game_ui.tscn")

static func contrast(a: Color,b: Color) -> float:
	var first:=a.srgb_to_linear().get_luminance()
	var second:=b.srgb_to_linear().get_luminance()
	return (maxf(first,second)+0.05)/(minf(first,second)+0.05)

func test_materials_and_migration() -> void:
	for canvas: Color in [Color("1a1f24"),Color("c8c8c8"),Color("e8eef2")]:
		var bright:=canvas.get_luminance()>0.6
		var backing:=canvas.lerp(UISkin.GLASS,0.85 if bright else 0.78)
		for ink: Color in [UISkin.INK,UISkin.MUTED,UISkin.ACCENT,UISkin.WARM,UISkin.DANGER]:
			check(contrast(ink,backing)>=4.5 and contrast(ink,UISkin.SHADE)>=4.5,"T-U1 text stays legible on classroom, wall and sky")
	for ink: Color in [PaperSurface.INK,PaperSurface.PEN,PaperSurface.RED]:
		check(contrast(ink,PaperSurface.PAPER)>=4.5,"T-U1 paper stock retains readable ink")
	check(GameSettings.normalize({},"Android").glass==1 and GameSettings.normalize({},"Linux").glass==0,"platform defaults on new and migrated configurations")
	check(GameSettings.normalize({"glass":30},"Android").glass==1 and GameSettings.normalize({"glass":-3},"Linux").glass==0,"malformed glass values recover")
	var path:=_test_path.get_base_dir()+"/glass-v5.json"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file:=FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify({"version":5,"values":{"quality":5,"render_scale":75,"fps_limit":40,"grain":0}}))
	file.close()
	var old:=GameSettings.new(path,"Android")
	check(old.load_file() and old.values.glass==1 and old.values.render_scale==75 and old.values.fps_limit==40 and old.values.quality==5,"v5 custom graphics survive the UI migration")
	var mood:=HorrorGlassState.new()
	for tier in 4:
		mood.patrol(tier,tier==3)
		mood.step(1.0,true)
		check(is_equal_approx(mood.fog,HorrorGlassState.FOG[tier]),"T-U3 graded fog")
	mood.uneasy=true
	mood.distortion=0
	mood.shake=false
	mood.step(.05,true)
	check(mood.refraction()==0.0 and mood.breath==0.0 and mood.lag_seconds()==0.0,"T-U4 comfort settings remove movement")
	mood.pause_open()
	check(not mood.handprint,"first day has no print")
	mood.weather(true,false,2)
	for i in 3:
		mood.step(1200,true)
		mood.pause_open()
		check(mood.handprint,"a print can appear after its game-time interval")
		mood.pause_open()
		check(not mood.handprint,"reopening pause preserves the cap")
	mood.step(1200,true)
	mood.pause_open()
	check(not mood.handprint and mood.prints==3,"same session caps marks")
	var resumed:=HorrorGlassState.new()
	resumed.restore_limiter(mood.limiter_record())
	resumed.day=2
	resumed.step(1200,true)
	resumed.pause_open()
	check(not resumed.handprint and resumed.prints==3,"local cooldown survives saving and continuing")
	mood.reset_run()
	mood.day=2
	mood.reduced=true
	mood.pause_open()
	check(not mood.handprint,"T-U4 reduced flashes suppresses the handprint")
	var archive:=ArchiveRules.new({"deaths":[{"id":"p","secret":false},{"id":"x","secret":true}],"cuts":[]})
	check(archive.visible("deaths").size()==1 and archive.visible("deaths")[0].id=="p","T-U10 unknown secrets do not disclose a row or inflate the public total")
	archive.state.unlocked.x=true
	check(archive.visible("deaths").size()==2 and archive.visible("deaths").filter(func(row: Dictionary) -> bool: return not row.secret).size()==1,"T-U10 a discovery adds only its private entry")
	var behavior:=FileAccess.get_file_as_string("res://game/presentation/ui/horror_glass_state.gd")
	check(not behavior.contains("res://game/features/") and not behavior.contains("get_module(") and not behavior.contains("school.san"),"T-U11 mood receives presentation signals only")
	var plain:=FileAccess.get_file_as_string("res://content/ui/glass/frosted_surface.gdshader")
	check(not plain.contains("hint_screen_texture"),"T-U5 static shader cannot implicitly copy the screen")

func test_interface() -> void:
	var ui: GameUI=INTERFACE.instantiate()
	root.add_child(ui)
	await process_frame
	ui.set_mode("play")
	ui.show_status("教学楼一楼","第四节","warn","17:42")
	ui.show_prompt("打开教室门")
	ui.show_notice("门外响起了脚步。")
	var native:=ui.glass.capable
	for pref in [0,1,2]:
		ui.apply_glass_settings(GameSettings.normalize({"glass":pref,"quality":2}))
		ui.glass._probe_done=true
		ui.glass.budget_ms=INF
		await process_frame
		await process_frame
		check(ui.glass.copies<=1 and ui.glass.live_count<=3,"T-U2 one copy and up to three live panes")
		if pref>0 or not native:
			check(ui.glass._copy==null and ui.glass.live_count==0,"T-U5 unavailable or disabled modes allocate no copy")
	ui.glass.capable=false
	ui.apply_glass_settings(GameSettings.normalize({"glass":0,"quality":4}))
	check(ui.glass.effective==1,"T-U6 no mipmapped screen sampling selects the fallback")
	ui.glass.capable=native
	for tier in [0,1]:
		ui.apply_glass_settings(GameSettings.normalize({"glass":0,"quality":tier}))
		await process_frame
		check(ui.glass._copy==null,"U1 smooth and balanced remain free of live copies")
	ui.glass.state.patrol(3,true)
	var pane:=ui._status_card.get_meta(&"glass_surface") as GlassSurface
	pane.refresh_mask()
	check(not pane.wiped_rects.is_empty() and int(pane.params[&"wipe_count"])>0,"T-U3 visible HUD labels generate clean regions")
	var source:=FileAccess.get_file_as_string("res://content/ui/glass/window.gdshaderinc")
	check(source.contains("text_mask(p)") and source.contains("permitted*(fog+") and source.contains("wiped_rects[i]"),"T-U3 shader masks weather inside all text rectangles")
	ui.apply_touch_scale(85)
	ui.set_touch_enabled(true)
	for id: String in TouchLayout.IDS:
		var button:=ui.touch_control(id)
		var minimum:=48.0 if id in ["stick","sprint","interact"] else 40.0
		check(minf(button.size.x,button.size.y)>=minimum,"T-U7 touch target "+id)
	var action:=ui.touch_control("interact") as TouchActionButton
	ui.glass.state.reduced=true
	action.button_down.emit()
	check(action._glass.params.get(&"pressure",0)==1.0,"T-U7 real button press updates its visible rim")
	action.button_up.emit()
	ui.apply_text_scale(150)
	ui.set_mode("pause")
	ui.show_settings(GameSettings.normalize({"glass":2,"text":150}))
	for i in 4: await process_frame
	var original_size:=root.size
	for dimensions: Vector2i in [Vector2i(960,540),Vector2i(960,600),Vector2i(1170,540),Vector2i(1200,540)]:
		root.size=dimensions
		for i in 3: await process_frame
		check(ui.settings_panel.controls.has("glass") and ui.settings_panel._close.is_visible_in_tree() and root.get_visible_rect().grow(1.0).encloses(ui.settings_panel._close.get_global_rect()),"T-U8 large text keeps the close button reachable "+str(dimensions))
	root.size=original_size
	check(not ui._status_line.text.to_lower().contains("san") and not ui._status_card.find_child("*San*",true,false),"T-U9 status contains no numerical sanity display")
	ui.queue_free()
	await process_frame
