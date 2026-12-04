extends SceneTree
## Capture the actual UI over three recorded campus views. All fixtures use public entries.
## GLASS_OUTPUT selects the raw, full-resolution output folder. GLASS_WORKER selects a ratio.
const PLATES := [
	"res://pictures/建模与光影优化/01-教室北窗的天光与课桌影子.png",
	"res://pictures/教学楼北侧柱廊/绿色广场回看教学楼.webp",
	"res://pictures/巡察者/01-教学楼1F走廊-巡察者迎面走来.jpg",
]
const PAGES := ["hud","pause","menu","bag","notes","map","choice","settings","archive","death","ending","touch"]
var ui: GameUI
var plate:=TextureRect.new()
var gel:=ColorRect.new()
var out: String
var saved:=0
var wanted:=PackedStringArray()

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	wanted=OS.get_environment("GLASS_PAGES").split(",",false)
	out=OS.get_environment("GLASS_OUTPUT")
	if out.is_empty(): out=ProjectSettings.globalize_path("res://build/previews/glass")
	DirAccess.make_dir_recursive_absolute(out)
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.add_child(plate)
	plate.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	plate.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
	plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(gel)
	gel.color=Color(0.62,0.035,0.028,0.24)
	gel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	gel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui=load("res://game/presentation/ui/game_ui.tscn").instantiate()
	root.add_child(ui)
	var ratios: Array=[960,1170]
	if not OS.get_environment("GLASS_WORKER").is_empty(): ratios=[int(OS.get_environment("GLASS_WORKER"))]
	for width: int in ratios:
		root.size=Vector2i(width,540)
		await process_frame
		for tier in 3:
			for backdrop in PLATES.size():
				var source:=Image.load_from_file(ProjectSettings.globalize_path(PLATES[backdrop]))
				if source==null: quit(2); return
				if backdrop==2:
					# Isolate the corridor and figure from this archived gameplay shot's old HUD.
					var extent:=Vector2(source.get_size())
					source=source.get_region(Rect2i(Vector2i(extent*Vector2(0.18,0.22)),Vector2i(extent*Vector2(0.67,0.60))))
				plate.texture=ImageTexture.create_from_image(source)
				gel.visible=backdrop==2
				var prefs:=GameSettings.normalize({"quality":2,"glass":tier})
				ui.apply_glass_settings(prefs)
				# Compare requested tiers independently of this offline software renderer's speed.
				ui.glass._probe_done=true
				ui.glass.budget_ms=INF
				for page: String in PAGES:
					if not wanted.is_empty() and not wanted.has(page): continue
					await present(page,prefs,backdrop)
					await process_frame
					await process_frame
					await RenderingServer.frame_post_draw
					var file:="%s/%s-%d-%d-%d-%s.webp"%[out,RenderingServer.get_current_rendering_method(),width,tier,backdrop,page]
					if root.get_texture().get_image().save_webp(file,false,0.85)!=OK:
						quit(3)
						return
					saved+=1
				print("glass matrix ",width," ",tier," ",backdrop," · ",saved)
	print("GLASS MATRIX PASS ",saved)
	quit()

func present(page: String,prefs: Dictionary,scene: int) -> void:
	if is_instance_valid(ui._layout_editor):
		ui._layout_editor.free()
		ui._layout_editor=null
	for panel in [ui.ach_panel,ui.settings_panel,ui.notes_panel,ui.map_panel,ui.death_panel,ui.ending_panel]:
		if is_instance_valid(panel): panel.hide()
	ui.hide_choice()
	ui.hide_bag()
	ui.show_choice_timer(0.0)
	ui.set_mode("play")
	ui.set_touch_enabled(false)
	ui.show_status("教学楼 · 一楼","自习","warn" if scene==2 else "safe","17:42")
	ui.show_hot("",["torch",""],["手电筒",""])
	ui.show_prompt("打开教室门")
	ui.show_stamina(69.0,100.0,false)
	ui.show_notice("小声一点。走廊里有人。")
	ui.glass.state.patrol(3 if scene==2 else 0,scene==2)
	ui.glass.state.step(1.0,true)
	await process_frame
	match page:
		"pause":
			ui.set_mode("pause")
			ui.pause_screen.reveal(true)
		"menu":
			ui.set_mode("menu")
			ui.menu_screen.open_now()
			ui.set_save_available(true)
		"bag":
			ui.show_bag([{"id":"torch","name":"手电筒","text":"照亮教学楼的暗处。","hot":0},{"id":"water","name":"饮用水","text":"一瓶水。","count":2,"hot":-1}])
		"notes":
			ui.show_notes({"goal":"教学楼一楼的值班室还亮着灯。","progress":[["检查走廊","先到楼梯间看看。",false]]})
		"map":
			var map:=ui.open_map([["teach","教学楼一楼"]],"teach","教学楼 · 一楼","探索过的房间会留在草图上。")
			var floor_data:=CampusData.layout("teach1")
			if floor_data.has("cols"):
				var seen:=PackedByteArray()
				seen.resize(int(floor_data.cols)*int(floor_data.rows))
				for i in seen.size(): seen[i]=int(i%int(floor_data.cols)<int(floor_data.cols)*0.68)
				map.show_floor(floor_data,seen,Callable(),Vector2(floor_data.ox+2.5*floor_data.tw,floor_data.oy+3.5*floor_data.th),0.7,true)
		"choice":
			ui.show_choice("教室门虚掩着，要进去吗？",["轻轻推开门","留在走廊"],true)
			ui.show_choice_timer(3.0)
		"settings":
			ui.set_mode("pause")
			ui.show_settings(prefs)
		"archive":
			ui.show_list("CG 档案馆",[
				{"id":"patrol","text":"巡察者","on":true,"memo":"走廊里的最后一幕。"},
				{"id":"public_02","text":"编号 02","on":false,"memo":""}])
		"death":
			ui.set_mode("dead")
			var args: Array=["楼梯口的脚步终于停住。","窗外的灯仍然亮着。","走廊",PackedStringArray(["听见脚步时可寻找掩护。"]),PackedStringArray(),"","patrol"]
			if ui.get_method_argument_count("show_death_card")>7: args.append(true)
			ui.callv("show_death_card",args)
			ui.death_panel.modulate.a=1.0
			await process_frame
			var reveal:=ui.get("_death_reveal") as Tween
			if reveal!=null: reveal.custom_step(5.0)
			var slide:=ui.get("_death_slide") as Tween
			if slide!=null: slide.custom_step(1.0)
		"ending":
			ui.set_mode("ending")
			if ui.has_method("set_card_frame"): ui.call("set_card_frame","gate",plate.texture)
			ui.show_ending("门外的天光","结局",["走出校门时，背后的铃声停了。"],"校园记录",[],"","gate")
			if ui.has_method("_type_ending"):
				ui.set("_ending_elapsed",120.0)
				ui.call("_type_ending",0.0)
		"touch":
			ui.set_mode("pause")
			ui.show_touch_layout_editor()
