class_name GameApp
extends Node
## Composition root: creates rules and connects input, worlds, UI and storage.

## Web version start: teach1, the player's own seat (ClassroomLayout.ownSeat).
@export var initial_world := "teach1"
@onready var router: WorldRouter = %WorldRouter
@onready var player: PlayerController = %Player
@onready var ui: GameUI = %UI

var session: GameSession
var saves := SaveStore.new()
var settings := GameSettings.new()
var _hint_cooldown := 0.0
var _choice_handler: Callable
var recollection := Recollection.new()
var _memory_loaded := false
var _death_hold := 0.0
var _death_wait := 0.0
## "" while alive, "fade" while the (not yet ported) death scene plays, "card" on the record card.
var _death_phase := ""
var _choice_left := 0.0
var _choice_count := 0
var speedrun := Speedrun.new()
var audio: AudioFx
var _seen_anomaly := ""
var _seen_lock := false
var _seen_phase := 0
var _seen_day := 1
var _seen_hide := false
var _seen_lock_ach := false
var _ach_started := ""
var _enter_cool := 0.0
var _audio_period := ""
var _bolt_next := 6.0
var _drive_view: CarChaseView
var _at_wheel := false
var playtest := Playtest.new()
var atmosphere_view := AtmosPresentation.new()
var _atmos_join_grace := 0.0
var debug_panel: DebugPanel
var debug_flow: DebugFlow
var maze_flow: MazeFlow
var knife_flow: KnifeFlow
var inception_flow: InceptionFlow
var rules_dlc_flow: RulesDlcFlow
var campus_extension := CampusExtensionFlow.new()
var archive_flow: ArchiveFlow
## The opening animation plays when the app is the running main scene (not under tests or capture scripts,
## which may set it explicitly before adding the app).
var play_boot := false
var wuda_roll: Callable = func() -> float: return randf()
var _school_taps: Array = []
var _graphics_applied: Dictionary = {}
var lan: LanFlow
var exam_flow := EntranceExamFlow.new()


func _ready() -> void:
	exam_flow.app = self
	add_child(exam_flow)
	router.coordinate_frame = player.get_parent() as Node3D
	router.world_preparing.connect(_configure_world_rendering)
	_register_otherworlds()
	get_viewport().size_changed.connect(_resize_render_target)
	audio = AudioFx.new()
	audio.name = "AudioFx"
	audio.coordinate_frame = router.coordinate_frame
	add_child(audio)
	audio.ambient_caption.connect(ui.show_sound_caption)
	maze_flow = MazeFlow.new()
	add_child(maze_flow)
	maze_flow.setup(self)
	knife_flow=KnifeFlow.new()
	knife_flow.app=self
	add_child(knife_flow)
	inception_flow=InceptionFlow.new()
	inception_flow.app=self
	add_child(inception_flow)
	debug_flow=DebugFlow.new()
	debug_flow.app=self
	add_child(debug_flow)
	rules_dlc_flow=RulesDlcFlow.new()
	rules_dlc_flow.app=self
	add_child(rules_dlc_flow)
	campus_extension.app = self
	archive_flow = ArchiveFlow.new()
	add_child(archive_flow)
	archive_flow.setup(self)
	var exit_flow := ApplicationExit.new()
	add_child(exit_flow)
	ui.quit_requested.connect(exit_flow.request)
	settings.load_file(DisplayServer.is_touchscreen_available() or OS.has_feature("web"))
	settings.apply_bindings()
	ui.interact_key = settings.key_text("interact").get_slice(" / ", 0)
	ui.set_keys_hint("%s 移动 · 鼠标环视\n%s 交互 · Esc 暂停" % ["".join([settings.key_text("move_forward").get_slice(" / ", 0), settings.key_text("move_left").get_slice(" / ", 0), settings.key_text("move_back").get_slice(" / ", 0), settings.key_text("move_right").get_slice(" / ", 0)]), ui.interact_key])
	# Honor the engine's explicit launch flags (also used by window-size tests).
	if OS.get_cmdline_args().has("--windowed"): settings.set_value("full_screen",0)
	elif OS.get_cmdline_args().has("--fullscreen"): settings.set_value("full_screen",1)
	ui.set_wuda_armed(settings.wuda_armed)
	ui.school_tapped.connect(_school_tapped)
	ui.ending_wake_requested.connect(knife_flow.wake)
	ui.settings_requested.connect(func() -> void: ui.show_settings(settings.values, settings.bindings))
	ui.binding_changed.connect(_binding_changed)
	ui.binding_cleared.connect(func(action: String, slot: int) -> void:
		var ok := KeyBindings.clear(settings.bindings, action, slot)
		_bindings_saved("已清除" if ok else "每个动作至少保留一个键"))
	ui.bindings_reset.connect(func(action: String) -> void:
		KeyBindings.reset(settings.bindings, action)
		settings.bindings = KeyBindings.normalize(settings.bindings)
		_bindings_saved("已全部恢复默认" if action == "" else "「%s」已恢复默认" % KeyBindings.label(action)))
	ui.setting_changed.connect(_setting_changed)
	ui.touch_layout_changed.connect(func(layout: Dictionary) -> void:
		settings.touch_layout = TouchLayout.normalize(layout)
		settings.save_file()
		ui.apply_touch_scale(settings.get_int("touch_size"),settings.touch_layout))
	ui.manual_requested.connect(_open_manual)
	ui.primary_requested.connect(_touch_primary)
	ui.torch_requested.connect(_touch_torch)
	ui.hot_requested.connect(_touch_hot)
	ui.glass.state.handprint_recorded.connect(_remember_window_marks)
	ui.bag_closed.connect(_close_bag)
	ui.debug_requested.connect(_toggle_debug)
	ui.dlc_requested.connect(func() -> void:
		if is_instance_valid(lan) and lan.active(): ui.show_notice("合作规则由房主在创建房间时统一选择；本局保持建房时的规则。")
		else: rules_dlc_flow.menu())
	ui.fullscreen_requested.connect(func() -> void: _setting_changed("full_screen", 1 - settings.get_int("full_screen")))
	ui.notes_requested.connect(_show_notes)
	ui.results_requested.connect(_open_results)
	ui.records_requested.connect(_open_records)
	ui.legacy_import_requested.connect(func(text: String) -> void:
		var why := import_legacy_save(text)
		ui.show_import_result(why))
	ui.grade_sound.connect(func(b: String) -> void: audio.play("ui.grade." + b))
	ui.map_requested.connect(_show_map)
	ui.map_route_requested.connect(func(route: String) -> void: _show_map("campus", route))
	ui.documents_closed.connect(_close_document)
	ui.notes_focus_requested.connect(_notes_focus)
	ui.handbook_action_requested.connect(_handbook_action)
	_apply_settings()
	# ui.click on every button press (audio.js click), including buttons made later (choices).
	get_tree().node_added.connect(func(n: Node) -> void:
		if n is BaseButton and n.is_inside_tree() and ui.is_ancestor_of(n):
			(n as BaseButton).pressed.connect(func() -> void: audio.play("ui.click")))
	for b: Node in ui.find_children("*", "BaseButton", true, false):
		(b as BaseButton).pressed.connect(func() -> void: audio.play("ui.click"))
	ui.new_requested.connect(_pick_talent.bind("easy", false))
	ui.new_hard_requested.connect(_pick_talent.bind("hard", false))
	ui.speedrun_requested.connect(_speedrun_menu)
	ui.achievements_requested.connect(_show_achievements)
	ui.archive_requested.connect(_show_archive)
	ui.terminal_command.connect(_terminal_command)
	ui.opening_finished.connect(_opening_done)
	ui.terminal_closed.connect(_terminal_closed)
	ui.sound_toggled.connect(func(on: bool) -> void: audio.muted = not on)
	ui.death_menu_requested.connect(return_to_menu)
	ui.death_restart_requested.connect(func() -> void:
		if session == null or lan.playing(): return
		var difficulty := story().diff
		return_to_menu()
		_pick_talent(difficulty,false))
	ui.load_requested.connect(_continue_with_loading)
	ui.save_requested.connect(save_game)
	ui.menu_requested.connect(return_to_menu)
	ui.pause_requested.connect(pause_game)
	ui.resume_requested.connect(resume_game)
	ui.touch_move.connect(player.set_touch_move)
	ui.touch_look.connect(player.look_from_touch)
	ui.touch_sprint.connect(player.set_touch_sprint)
	player.touch_sprint_changed.connect(ui.show_touch_sprint)
	ui.interact_requested.connect(player.request_interaction)
	ui.drive_reply_requested.connect(_reply_drive)
	ui.branch_abandon_requested.connect(func() -> void: lan.send("boss_abandon"))
	player.focus_changed.connect(func(_text: String) -> void:
		_hint_cooldown = 0.0
		if not player.network_driven: _refresh_interaction_prompt())
	player.interaction_requested.connect(_interact)
	player.priority_interaction = _plane_interactable
	player.free_interaction_requested.connect(_campus_interact)
	ui.choice_selected.connect(_choice_made)
	ui.lift_close_requested.connect(_lift_close)
	ui.item_use_requested.connect(_use_item)
	ui.item_hot_requested.connect(_set_hot)
	ui.item_drop_requested.connect(_drop_item)
	ui.item_move_requested.connect(_move_bag_stack)
	ui.bag_sort_requested.connect(_sort_bag)
	ui.pack_drop_requested.connect(_put_down_pack)
	ui.pack_store_requested.connect(_choose_pack)
	ui.torch_charge_requested.connect(_torch_charge)
	ui.boot_cue.connect(func(id: String) -> void: audio.play(id))
	return_to_menu()
	lan = LanFlow.new()
	lan.name = "Lan"
	lan.app = self
	add_child(lan)
	if play_boot or get_tree().current_scene == self:
		ui.menu_entrance = true
		ui.play_boot(settings.get_int("reduce_flash") == 1)


func _make_session() -> GameSession:
	return SessionFactory.create()

func campus() -> CampusModule:
	return session.modules.get_module(&"campus.world") as CampusModule if session != null else null


func branch() -> OtherworldBranch:
	return session.modules.get_module(&"story.otherworld_branch") as OtherworldBranch if session != null else null


func _register_otherworlds() -> void:
	var generated := PackedScene.new()
	var chamber := OtherworldMazeView.new()
	generated.pack(chamber)
	chamber.free()
	for id: String in OtherworldBranch.WORLDS:
		var definition := WorldDefinition.new()
		definition.world_id = StringName(id)
		definition.advances_calendar = false
		if id == OtherworldBranch.LAB:
			for original: WorldDefinition in router.worlds:
				if original.world_id == &"lab1":
					definition.scene = original.scene
					definition.properties = original.properties.duplicate()
					break
		else:
			definition.scene = generated
			definition.properties = {"boss": id == OtherworldBranch.MAZE}
		router.worlds.append(definition)


func maze() -> MazeModule:
	return session.modules.get_module(&"campus.maze") as MazeModule if session != null else null


func dread() -> DreadModule:
	return session.modules.get_module(&"story.dread") as DreadModule if session != null else null


func runscore() -> RunScoreModule:
	return session.modules.get_module(&"progress.score") as RunScoreModule if session != null else null


func camera() -> CameraModule:
	return session.modules.get_module(&"phone.camera") as CameraModule if session != null else null


func exploration() -> ExplorationModule:
	return session.modules.get_module(&"campus.exploration") as ExplorationModule if session != null else null


func investigation() -> InvestigationModule:
	return session.modules.get_module(&"story.investigation") as InvestigationModule if session != null else null


func mono() -> MonoModule:
	return session.modules.get_module(&"story.mono") as MonoModule if session != null else null


func atmos() -> AtmosModule:
	return session.modules.get_module(&"story.atmos") as AtmosModule if session != null else null


func classmates() -> ClassmatesModule:
	return session.modules.get_module(&"school.classmates") as ClassmatesModule if session != null else null


func marks() -> MarksModule:
	return session.modules.get_module(&"campus.marks") as MarksModule if session != null else null


func paper() -> PaperPlaneModule:
	return session.modules.get_module(&"story.paper_plane") as PaperPlaneModule if session != null else null


func gaze() -> WindowGazeModule:
	return session.modules.get_module(&"story.window_gaze") as WindowGazeModule if session != null else null


func tales() -> TalesModule:
	return session.modules.get_module(&"campus.tales") as TalesModule if session != null else null


func days() -> DayModule:
	return session.modules.get_module(&"school.days") as DayModule if session != null else null


## Calendar-only modifier, also composed with the room-specific talent in SchoolModule.
func _drain_mul() -> float:
	return days().drain_mul(school().day, school().tsec) if days() != null and school() != null else 1.0


func exchange() -> ExchangeModule:
	return session.modules.get_module(&"story.exchange") as ExchangeModule if session != null else null


func body() -> BodyModule:
	return session.modules.get_module(&"body.injury") as BodyModule if session != null else null


func fake_normal() -> FakeNormalModule:
	return session.modules.get_module(&"story.fake_normal") as FakeNormalModule if session != null else null


func talent() -> TalentModule:
	return session.modules.get_module(&"story.talent") as TalentModule if session != null else null


func phone() -> PhoneModule:
	return session.modules.get_module(&"phone.network") as PhoneModule if session != null else null


func broadcast() -> BroadcastModule:
	return session.modules.get_module(&"story.broadcast") as BroadcastModule if session != null else null


func facilities() -> FacilitiesModule:
	return session.modules.get_module(&"campus.facilities") as FacilitiesModule if session != null else null


func garage() -> GarageModule:
	return session.modules.get_module(&"garage.world") as GarageModule if session != null else null


func achievements() -> AchievementsModule:
	return session.modules.get_module(&"profile.achievements") as AchievementsModule if session != null else null


func _profile_path() -> String:
	return saves.side_path("achievements.json")


func _load_profile(into: AchievementsModule) -> void:
	var path := _profile_path()
	if into != null and FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary and SaveSchema.is_json_value(parsed):
			into.load_profile(parsed)


func _save_profile(from: AchievementsModule) -> void:
	var path := _profile_path()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(from.profile()))
		file.close()


## Report one fact; unlocked entries are announced and the profile is stored.
func fact(f: Dictionary) -> void:
	if is_instance_valid(lan) and lan.active(): return
	if is_instance_valid(debug_flow): debug_flow.observe(f)
	var ach := achievements()
	if ach == null:
		return
	_score_fact(f)
	playtest.event("事实", String(f.get("kind", "")), _playtest_state())
	rules_dlc_flow.fact(f)
	ach.fact(f, runscore() != null and runscore().trusted and not rules_dlc_flow.module().active())
	for e: Dictionary in ach.take_events():
		ui.show_notice("成就：%s" % e["name"])
		audio.achieve(String(e.get("tier", "n")))
		_save_profile(ach)


func _show_achievements() -> void:
	var view := achievements()
	if view == null:
		view = AchievementsModule.new(AnomalyModule.IDS.size() - 1)
		_load_profile(view)
	ui.show_achievements(view.entries(), view.points())


func _show_archive() -> void:
	archive_flow.open()

func routes() -> RoutesModule:
	return session.modules.get_module(&"story.routes") as RoutesModule if session != null else null


func anomaly() -> AnomalyModule:
	return session.modules.get_module(&"anomaly.world") as AnomalyModule if session != null else null


func patrol() -> PatrolModule:
	return session.modules.get_module(&"patrol.world") as PatrolModule if session != null else null


func story() -> StoryModule:
	return session.modules.get_module(&"story.death") as StoryModule if session != null else null


func knife() -> KnifeModule:
	return session.modules.get_module(&"story.knife") as KnifeModule if session != null else null


func wuda_kid() -> WudaKidModule:
	return session.modules.get_module(&"story.wuda_kid") as WudaKidModule if session != null else null


func inception() -> InceptionModule:
	return session.modules.get_module(&"story.inception") as InceptionModule if session!=null else null


func _school_tapped(now_ms: float = -1.0) -> void:
	if not ui.menu.visible: return
	if not WudaKidModule.tap(_school_taps,Time.get_ticks_msec() if now_ms<0 else now_ms): return
	settings.wuda_armed=not settings.wuda_armed
	settings.save_file()
	ui.set_wuda_armed(settings.wuda_armed,true)
	audio.play("ui.blink")


func items() -> InventoryModule:
	return session.modules.get_module(&"items.bag") as InventoryModule if session != null else null


func school() -> SchoolModule:
	return session.modules.get_module(&"school.day") as SchoolModule if session != null else null


func elevator() -> ElevatorModule:
	return session.modules.get_module(&"campus.elevator") as ElevatorModule if session != null else null


func lift_crowd() -> LiftCrowdModule:
	return session.modules.get_module(&"campus.lift_crowd") as LiftCrowdModule if session != null else null


var _lift_crowd_fx: LiftCrowdFx


## The prologue: the game waits (paused) until the pages are read or skipped.
var _opening_cut: OpeningCut
var _dream_wake: DreamWakeCut
var _pause_after_dream_wake := false
var _protection_cue: SurvivalEffect
var _ending_cut: EndingCut


## The opening scene is on (the live cutscene, or the text pages that stand in for it).
func opening_busy() -> bool:
	return exam_flow.active() or ui.opening_on() or (_opening_cut != null and _opening_cut.on)


func _play_opening(after_exam: bool = false) -> void:
	if session == null:
		return
	player.enabled = false
	if not lan.playing(): get_tree().paused = true
	var world := _campus_world()
	var room: Variant = campus().room(session.world_id) if campus() != null else null
	if world != null and room != null and session.world_id == "teach1" and DisplayServer.get_name() != "headless":
		var seen := saves.side_path("opening_seen")
		if _opening_cut != null and is_instance_valid(_opening_cut):
			_opening_cut.queue_free()
		_opening_cut = OpeningCut.new()
		_opening_cut.name = "OpeningCut"
		add_child(_opening_cut)
		_opening_cut.finished.connect(func(skipped: bool) -> void:
			DirAccess.make_dir_recursive_absolute(seen.get_base_dir())
			var f := FileAccess.open(seen, FileAccess.WRITE)
			if f != null:
				f.store_string(session.character_id)
				f.close()
			_opening_done(skipped))
		_opening_cut.audio = audio
		_opening_cut.show_waking = after_exam
		var at := CampusGeometry.to_world(room,player.position.x,player.position.z)
		CampusEntryLog.mark("opening actors " + session.world_id)
		_show_classmates(classmates(),room,at,0)
		_opening_cut.begin(world, room, player, ui, after_exam or FileAccess.file_exists(seen), session.character_id)
		return
	ui.show_opening(session.character_id, after_exam)


func _opening_done(_skipped: bool) -> void:
	if exam_flow.cut_finished(): return
	CampusEntryLog.mark("playable")
	if _skipped and playtest.recording:
		playtest.horror.skip()
	get_tree().paused = false
	if session == null:
		return
	player.enabled = true
	_resume_mouse()
	speedrun.start()
	fact({"kind": "opening"})
	ui.show_notice(OpeningStory.handover(session.character_id))


## TalentPick: the new-game talent screen (seven cards and a random pick).
func _speedrun_path() -> String:
	return saves.side_path("speedrun.json")


func _read_speedrun() -> Dictionary:
	var path := _speedrun_path()
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			return parsed
	return {"version": 1, "recent": [], "best": {}}


func _write_speedrun(record: Dictionary) -> void:
	var path := _speedrun_path()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(record))
		file.close()


## A speedrun result: stored, reported as a fact; returns the summary line.
func _speedrun_result(res: Dictionary, record: Dictionary) -> String:
	if res.is_empty():
		return ""
	_write_speedrun(record)
	var rec: Dictionary = res["rec"]
	fact({"kind": "speedrun", "status": rec["status"], "route": rec["route"], "ms": rec["ms"], "diff": rec["diff"]})
	var suffix := "（个人最佳）" if bool(res["pb"]) else ""
	if rec["status"] == "invalid":
		suffix = "（无效：%s）" % Speedrun.reason_text(String(rec.get("reason", "")))
	return "速通 %s%s" % [Speedrun.fmt(int(rec["ms"])), suffix]


func _speedrun_menu() -> void:
	_choice_count += 1
	var mine := _choice_count
	_choice_handler = func(index: int) -> void:
		if mine != _choice_count:
			return
		match index:
			0, 1:
				_pick_talent("easy" if index == 0 else "hard", true)
			2:
				ui.show_list("速通记录（规则版本 %d · 本机）" % Speedrun.RULES, Speedrun.rows(_read_speedrun()))
	ui.show_choice("速通：从第一次能操作起计时，到真结局停表；暂停也照常计时。速通不写普通存档，也不能读档接着跑。", ["预知梦 · 速通", "梦魇 · 速通", "速通记录"])


func _pick_talent(difficulty: String, speed: bool = false) -> void:
	if not speed and saves.exists():
		_choice_count += 1
		var request := _choice_count
		_choice_handler = func(index: int) -> void:
			if index == 1 and request == _choice_count: _show_new_selection(difficulty, speed)
		ui.show_choice("这里有一局单人进度。新周目的下一次保存会覆盖这局。", ["保留原进度", "开始新周目"])
		return
	_show_new_selection(difficulty, speed)


func _show_new_selection(difficulty: String, speed: bool) -> void:
	var entries: Array = []
	for k: String in TalentModule.KEYS:
		var d: Dictionary = TalentModule.DEF[k]
		entries.append({"name":d["n"], "role":d["role"], "effect":d["does"], "limit":d["limit"], "art":UIArt.talent(k)})
	entries.append({"name":"随机天赋", "role":"让命运替你选择。", "effect":"确认开始时，从可选天赋中随机获得一种。", "limit":"同样遵守抽中天赋的全部限制；浏览或取消不会抽取。", "art":UIArt.talent("random")})
	_choice_count += 1
	var mine := _choice_count
	_choice_handler = func(index: int) -> void:
		if mine != _choice_count or index < 0 or index > TalentModule.KEYS.size():
			return
		var pick := String(TalentModule.KEYS[index]) if index < TalentModule.KEYS.size() else String(TalentModule.KEYS[randi() % TalentModule.KEYS.size()])
		_start_at_desk(difficulty, pick, ui.selection_panel.character_id, speed)
	ui.show_selection("选择天赋", ("梦魇" if difficulty == "hard" else "预知梦") + (" · 速通" if speed else " · 每局一个"), entries)


func _start_at_desk(difficulty: String, pick: String, character: String, speed: bool) -> void:
	_load_then(initial_world, func() -> void:
		if speed: speedrun.arm(difficulty)
		else: speedrun.disarm()
		if start_new_game(difficulty, pick, character): exam_flow.begin(), null, false, true)


## Carry what can be carried of an old Web save into a new run (game/features/compatibility/legacy_save.gd). Returns "" or why not.
func import_legacy_save(text: String) -> String:
	var parser := JSON.new()
	if parser.parse(text.strip_edges()) != OK:
		return "不是有效的 JSON 存档"
	var p := LegacySave.plan(parser.data, CampusData.rooms(), CampusData.campus().get("items", {}), TalentModule.KEYS)
	if not String(p["error"]).is_empty():
		return String(p["error"])
	var candidate := _make_session()
	if candidate == null:
		return "无法创建存档会话"
	candidate.start(String(p["world"]))
	var base := candidate.capture({"position":[0.0,0.01,0.0],"yaw":0.0,"pitch":0.0})
	var converted := LegacyState.new().convert(p, base, CampusData.rooms(), CampusData.campus(), CampusData.maze_geometry())
	if not String(converted["error"]).is_empty():
		return String(converted["error"])
	var snapshot: Dictionary = converted["snapshot"]
	var why := candidate.validate(snapshot, router.known_ids())
	if not why.is_empty():
		return "旧存档无法恢复：" + why
	snapshot = CampusMapMigration.single(snapshot)
	why = router.switch_to(String(snapshot["world_id"]))
	if not why.is_empty():
		return why
	# All parsing, conversion and validation finish before touching the current run or sidecars.
	speedrun.disarm()
	ui.speedrun_text = ""
	candidate.restore(snapshot)
	_install_session(candidate, _resume_pose(candidate.world_id, snapshot["player"]))
	_restore_loaded_world()
	var note := "已恢复旧版进度：路线、背包、时钟、巡察和异象状态已接续。"
	if not (p["dropped"] as Array).is_empty():
		note += "\n未识别物品保留在导入原文中：" + "、".join(p["dropped"])
	ui.show_notice(note)
	return ""


var _starting := false
var _load_generation := 0


## True while the loading screen reads a run's models (the run has not started yet).
func starting() -> bool:
	return _starting


const ENTRY_PHYSICS_BUDGET_USEC := 4500


## Leave the cover in place for a cooperative load until the room releases it.
func _load_then(world_id: String, work: Callable, entry_pose: Variant = null, hold_for_team: bool = false, normal_campus: bool = false) -> void:
	if _starting:
		return
	_starting = true
	CampusEntryLog.mark("load %s tier=%d" % [world_id, CampusData.tier])
	_load_generation += 1
	var generation := _load_generation
	var curtain := ui.show_loading()
	curtain.normal_campus = normal_campus
	await get_tree().process_frame
	await get_tree().process_frame
	if generation != _load_generation: return
	if world_id == "out" or CampusData.rooms().has(world_id):
		if router.continuous_campus:
			await _prepare_school_entry(world_id, entry_pose, generation)
			if generation != _load_generation: return
		if not router.continuous_campus or not router.resident.space.contains(world_id):
			ui.set_loading(0.90 if router.continuous_campus else 0.05)
			router.prepare_background(world_id)
			while router.pending(world_id) and not router.warm(world_id):
				router.poll_preparation()
				await get_tree().process_frame
				if generation != _load_generation: return
	ui.set_loading(0.95)
	await get_tree().process_frame
	if generation != _load_generation: return
	CampusEntryLog.mark("activate " + world_id)
	work.call()
	if generation != _load_generation: return
	# Build the first visible objects during entry. Neither action advances
	# gameplay or consumes a network snapshot. A cancelled load owns no work.
	var spawn := _campus_world() if session != null else null
	if spawn != null and spawn.resident and not hold_for_team:
		if spawn.mirror_view != null and tales() != null and spawn.mirror_view.count() == 0:
			spawn.mirror_view.build(spawn.layout, tales().mirrors(session.world_id))
		if items() != null and not lan.playing():
			_ground_step(items())
	if not hold_for_team:
		ui.set_loading(0.98)
		if DisplayServer.get_name() != "headless": await RenderingServer.frame_post_draw
		if generation != _load_generation: return
		if DisplayServer.get_name() == "headless":
			ui.hide_loading()
		else:
			var restore_input := player.enabled
			player.enabled = false
			player.clear_input()
			ui.finish_loading()
			await curtain.tree_exited
			if generation != _load_generation: return
			if restore_input and ui._mode == "play" and not get_tree().paused:
				player.enabled = true
	_starting = false
	if not hold_for_team and CampusEntryLog.available() and session != null:
		if is_instance_valid(curtain) and curtain.is_inside_tree(): await curtain.tree_exited
		await RenderingServer.frame_post_draw
		if generation == _load_generation and session != null:
			CampusEntryLog.mark("first frame " + session.world_id)


func _prepare_school_entry(world_id: String, entry_pose: Variant, generation: int) -> void:
	var ids := router.school_ids()
	var school := router.resident
	# Load the full connected collision world. Keep visual models close to the
	# spawn, with the same predictive streaming used when moving between floors.
	school.nearby_visuals = true
	var visual_ids := PackedStringArray()
	var at := Vector3.ZERO
	var entry_neighbours := PackedStringArray()
	var connected := school.space.contains(world_id)
	if connected:
		var pose := CampusData.rules().start_pose() if world_id == initial_world else CampusData.rules().default_spawn(world_id)
		var location: Variant = entry_pose.get("position") if entry_pose is Dictionary else pose["position"]
		if not location is Array or location.size() != 3 or not location.all(func(v: Variant) -> bool: return SaveSchema.number_in(v, -10000, 10000)):
			location = pose["position"]
		var local := Vector3(location[0], location[1], location[2])
		at = school.space.frame(world_id) * local
		if school.mobile_streaming:
			entry_neighbours = CampusConnections.nearby(world_id, local, CampusResident.INDOOR_VIEW_DISTANCE)
		# Start the spawn model while the main thread installs the remaining colliders.
		# Use the same resident queue so cancellation and tier changes still apply.
		school.prepare(world_id, false)
		school.warm_entry_models(PackedStringArray([world_id]))
	var slice_started := Time.get_ticks_usec()
	for i in ids.size():
		var id := ids[i]
		if not school.regions.has(id): school.prepare(id, false)
		var near_spawn := entry_neighbours.has(id) if school.mobile_streaming else connected and school.near_view(id, at, world_id, 5.0)
		if id == world_id or CampusResident.permanent_model(id) or near_spawn:
			visual_ids.append(id)
		if Time.get_ticks_usec() - slice_started >= ENTRY_PHYSICS_BUDGET_USEC:
			ui.set_loading(0.05 + 0.40 * float(i + 1) / ids.size())
			await get_tree().process_frame
			if generation != _load_generation: return
			slice_started = Time.get_ticks_usec()
	if connected:
		visual_ids.remove_at(visual_ids.find(world_id))
		visual_ids.insert(0, world_id)
	school.warm_entry_models(visual_ids)
	var shown := -1
	while school.entry_models_left() > 0:
		var complete := visual_ids.size() - school.entry_models_left()
		if shown != complete:
			ui.set_loading(0.45 + 0.45 * float(complete) / visual_ids.size())
			shown = complete
		await get_tree().process_frame
		if generation != _load_generation: return
	ui.set_loading(0.90)


func cancel_loading() -> void:
	_load_generation += 1
	_starting = false
	if is_instance_valid(router.resident): router.resident.cancel_entry_models()
	ui.hide_loading()


## 继续入梦 from the main menu: the same loading screen, then the ordinary load. The pause menu's reload and
## direct callers keep calling load_game.
func _continue_with_loading() -> void:
	if _starting: return
	_load_save_result({}, session == null)


func start_new_game(difficulty: String = "easy", talent_id: String = "none", character_id: String = StudentCast.DEFAULT) -> bool:
	var candidate := _make_session()
	if candidate == null:
		return false
	var error := router.switch_to(initial_world)
	if not error.is_empty():
		ui.show_notice(error)
		return false
	candidate.start(initial_world)
	candidate.character_id = StudentCast.resolve(character_id)
	var fate := candidate.modules.get_module(&"story.death") as StoryModule
	if fate != null:
		fate.diff = difficulty if difficulty in StoryModule.DIFFICULTIES else "easy"
	var weirdness := candidate.modules.get_module(&"anomaly.world") as AnomalyModule
	if weirdness != null:
		weirdness.begin_run(fate.diff if fate != null else "easy")
	var gift := candidate.modules.get_module(&"story.talent") as TalentModule
	var bag0 := candidate.modules.get_module(&"items.bag") as InventoryModule
	if bag0 != null and initial_world == CampusData.rules().start_world(): bag0.start_hands()
	if gift != null:
		gift.pick(talent_id)
		if gift.has("tech") and bag0 != null:
			bag0.add("phone")
			bag0.take_notices()
	var kid := candidate.modules.get_module(&"story.wuda_kid") as WudaKidModule
	var kid_roll := float(wuda_roll.call()) if not settings.wuda_armed and speedrun.run.is_empty() else 1.0
	kid.start(settings.wuda_armed, kid_roll, not speedrun.run.is_empty(), candidate.modules.get_module(&"items.bag") as InventoryModule)
	var cars := candidate.modules.get_module(&"garage.world") as GarageModule
	if cars != null:
		cars.set_seed(int(Time.get_ticks_usec() % 2147483647))
	var fac := candidate.modules.get_module(&"campus.facilities") as FacilitiesModule
	if fac != null:
		fac.set_seed(int((Time.get_ticks_usec() * 7) % 2147483647))
	var radio := candidate.modules.get_module(&"story.broadcast") as BroadcastModule
	if radio != null:
		radio.set_seed(int((Time.get_ticks_usec() * 13) % 2147483647))
	var mk := candidate.modules.get_module(&"campus.marks") as MarksModule
	if mk != null:
		mk.last_life = _read_side("last_life.json")
	var pp := candidate.modules.get_module(&"story.paper_plane") as PaperPlaneModule
	if pp != null:
		pp.roll(int((Time.get_ticks_usec() * 37) % 2147483647))
	var wg := candidate.modules.get_module(&"story.window_gaze") as WindowGazeModule
	if wg != null:
		wg.set_seed(int((Time.get_ticks_usec() * 31) % 2147483647))
	var dm := candidate.modules.get_module(&"school.days") as DayModule
	if dm != null:
		dm.set_seed(int((Time.get_ticks_usec() * 29) % 4294967295))
	var visit := candidate.modules.get_module(&"story.exchange") as ExchangeModule
	if visit != null:
		visit.roll(int((Time.get_ticks_usec() * 23) % 2147483647))
	var net := candidate.modules.get_module(&"phone.network") as PhoneModule
	if net != null:
		net.set_seed(int((Time.get_ticks_usec() * 17) % 2147483647))
		(candidate.modules.get_module(&"school.weather") as CampusWeather).set_seed(hash(net.run_seed))
		(candidate.modules.get_module(&"story.otherworld_branch") as OtherworldBranch).set_seed(hash(net.run_seed))
		var mates := candidate.modules.get_module(&"school.classmates") as ClassmatesModule
		if mates != null:
			mates.set_seed(net.run_seed)
		var mood := candidate.modules.get_module(&"story.atmos") as AtmosModule
		if mood != null:
			mood.set_seed(net.run_seed)
	var scoring := candidate.modules.get_module(&"progress.score") as RunScoreModule
	var dlc:=candidate.modules.get_module(&"dlc.campus_rules") as RulesDlcModule
	dlc.start(settings.rules_armed,net.run_seed)
	if scoring != null:
		scoring.begin("s%d%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000])
		_persist_replay_checkpoint(true)
		_runlog.begin(scoring.run)
	var extension_error := campus_extension.start(candidate)
	var rules := candidate.modules.get_module(&"campus.world") as CampusModule
	var pose := rules.start_pose() if rules != null and initial_world == rules.start_world() else router.current.spawn_pose()
	# Game.start: the run begins seated on the player's own seat in teach1.
	var day_rules := candidate.modules.get_module(&"school.day") as SchoolModule
	if day_rules != null and rules != null and initial_world == rules.start_world():
		var seated := day_rules.start_seated(initial_world)
		if not seated.is_empty():
			pose = seated
	if bag0 != null and bag0.worn_pack.is_empty():
		bag0.ground.append(bag0.seat_pack(initial_world, pose, day_rules.seat_id))
	_install_session(candidate, pose)
	if dread() != null:
		dread().set_context(_dread_context())
		dread().enter(session.world_id)
	if atmos() != null:
		atmos().enter(session.world_id)
	if rules != null and rules.knows(initial_world):
		ui.show_notice(String(rules.room(initial_world)["name"]) if rules.room(initial_world) != null else "武大附中 · 校园")
	else:
		ui.show_notice("走到前方告示牌，按 E 或触屏交互。这里用于验证移植接口。")
	if extension_error.is_empty():
		campus_extension.enter(initial_world)
	else:
		ui.show_notice(extension_error)
	return true


## Break the callback links between the rule modules of a finished session (they reference
## each other through Callables; leaving them would keep the whole session alive).
func _unwire(old: GameSession) -> void:
	if old == null:
		return
	var old_paper:=old.modules.get_module(&"story.paper_plane") as PaperPlaneModule
	if old_paper!=null: old_paper.text_override=Callable()
	var fac := old.modules.get_module(&"campus.facilities") as FacilitiesModule
	if fac!=null: fac.rest_intercept=Callable()
	var lift := old.modules.get_module(&"campus.elevator") as ElevatorModule
	if lift != null:
		lift.unsafe_check = Callable()
		lift.closed_hook = Callable()
		lift.crowd = null
	var watcher := old.modules.get_module(&"patrol.world") as PatrolModule
	if watcher != null:
		watcher.elevator = null
		watcher.zone_active = func(_z: Dictionary) -> bool: return false
		watcher.camouflage = Callable()
		watcher.nav.door_open = func(_room: String, _c: int, _r: int) -> bool: return false
	var rules := old.modules.get_module(&"campus.world") as CampusModule
	if rules != null:
		rules.car_hint = Callable()
		rules.door_blocked = Callable()
		var day_old := old.modules.get_module(&"school.day") as SchoolModule
		if day_old != null:
			day_old.danger_mul = Callable()
			if day_old.sanity_lost.is_connected(_report_sanity): day_old.sanity_lost.disconnect(_report_sanity)
		var route_old := old.modules.get_module(&"story.routes") as RoutesModule
		if route_old != null:
			route_old.face_remedy = Callable()
		rules.facility_hint = Callable()
		rules.rest_out = Callable()
		rules.has_item = func(_id: String) -> bool: return false
		for connection: Dictionary in rules.door_changed.get_connections():
			rules.door_changed.disconnect(connection["callable"])


func _install_session(candidate: GameSession, pose: Dictionary) -> void:
	_ground_handoff.clear()
	_clear_pickup_focus()
	if is_instance_valid(_hands): _hands.cancel_action()
	atmosphere_view.clear(self)
	_atmos_join_grace = 30.0 if player.network_driven else 0.0
	if not playtest.recording: playtest.horror = HorrorStats.new()
	_cancel_cinematics()
	_fake_people_clear()
	_close_mic()
	ui.hide_terminal()
	_reset_sensory()
	if session != null:
		_unwire(session)
		session.stop()
	session = candidate
	if routes()!=null and phone()!=null: routes().bind_run(phone().run_seed)
	if is_instance_valid(router.resident) and items() != null:
		for region: CampusWorld in router.resident.regions.values():
			if region.loot_fixtures != null:
				region.loot_fixtures.apply(items().open_loot_sites, false)
	var mark_file:=_window_mark_file()
	ui.glass.state.restore_limiter(_read_side(mark_file) if not mark_file.is_empty() else null)
	_map_route = ""
	_stream_tick = 0.0
	_load_profile(achievements())
	_leave_drive()
	if campus() != null and garage() != null:
		campus().car_hint = garage().car_hint
	if campus() != null and classmates() != null:
		campus().door_blocked = classmates().blocked
	if campus() != null and facilities() != null:
		campus().facility_hint = facilities().hint
		facilities().rest_intercept=inception_flow.rest
	var gift_now := talent()
	if gift_now != null:
		if school() != null:
			school().danger_mul = func(kind: String) -> float: return gift_now.danger_mul(kind) * _drain_mul()
		if routes() != null:
			routes().face_remedy = gift_now.face_remedy
		campus().rest_out = facilities().rest_out
	_seen_day = school().day if school() != null else 1
	_seen_hide = false
	_seen_lock_ach = false
	_ach_started = ""
	session.notice_requested.connect(ui.show_notice)
	var day_rules := school()
	if day_rules != null and not player.network_driven: day_rules.sanity_lost.connect(_report_sanity)
	player.seated = day_rules != null and day_rules.reconcile_seat(session.world_id, pose)
	var lift_rules := elevator()
	if lift_rules != null:
		lift_rules.crowd = lift_crowd()
	var watcher := patrol()
	var radio_now := broadcast()
	if watcher != null and radio_now != null:
		watcher.zone_active = func(z: Dictionary) -> bool: return z.get("when") == "broadcast" and radio_now.zone_live()
		watcher.camouflage = radio_now.cover
	if lift_rules != null and day_rules != null:
		var weird := anomaly()
		lift_rules.unsafe_check = func() -> bool: return (weird != null and weird.is_active()) or day_rules.inspection_pending() or (watcher != null and watcher.local_chase())
		if watcher != null:
			lift_rules.closed_hook = watcher.elevator_closed
	if watcher != null:
		watcher.elevator = lift_rules
		var campus_rules := campus()
		watcher.nav.door_open = func(room_id: String, c: int, r: int) -> bool: return campus_rules != null and campus_rules.is_open("%s:%d:%d" % [room_id, c, r])
	player.hiding = watcher != null and bool(watcher.hide["on"])
	var rules := campus()
	if rules != null:
		rules.door_changed.connect(_door_changed)
	var bag := items()
	if rules != null and bag != null:
		rules.has_item = bag.has
	player.restore_pose(pose)
	_sync_world()
	debug_flow.session_started()
	rules_dlc_flow.install()
	maze_flow.changed_world(true)
	inception_flow.changed_world()
	player.show()
	ui.set_save_available(saves.exists())
	resume_game()


func _dead() -> bool:
	return story() != null and story().over()


func save_game(quiet: bool = false) -> void:
	if _death_phase == "dream_wake": return
	if is_instance_valid(lan) and lan.playing():
		lan.network.save()
		return
	if session == null or not session.running or _dead() or not speedrun.run.is_empty():
		return
	_write_save_checkpoint(session.capture(player.capture_pose()), quiet)


func _write_save_checkpoint(snapshot: Dictionary, quiet: bool) -> void:
	var error := session.validate(snapshot, router.known_ids())
	if error.is_empty():
		error = saves.write(snapshot)
		if error.is_empty():
			_persist_replay_checkpoint()
			_remember_window_marks()
	if not quiet or not error.is_empty():
		ui.show_notice("已保存测试进度。" if error.is_empty() else error)
	ui.set_save_available(saves.exists())


func _window_mark_file() -> String:
	var score:=runscore()
	return "" if score==null or score.run.is_empty() else "ui-window-"+score.run.sha256_text().left(20)+".json"

func _remember_window_marks() -> void:
	var file:=_window_mark_file()
	if not file.is_empty(): _write_side(file,ui.glass.state.limiter_record())


func load_game() -> void:
	_load_save_result({})


func _load_save_result(result: Dictionary, with_loading: bool = false) -> void:
	if is_instance_valid(lan) and lan.active():
		ui.show_notice("合作存档由房主在大厅恢复。")
		return
	if result.is_empty(): result = saves.read()
	if result.has("error"):
		ui.show_notice(result["error"])
		return
	var candidate := _make_session()
	if candidate == null:
		return
	var data: Dictionary = result["data"]
	var error := candidate.validate(data, router.known_ids())
	if not error.is_empty():
		ui.show_notice(error)
		return
	data = CampusMapMigration.single(data)
	if with_loading:
		_load_then(data["world_id"], _restore_save.bind(candidate, data), data["player"], false, EntranceExam.pending_in(data))
	else:
		_restore_save(candidate, data)


func _restore_save(candidate: GameSession, data: Dictionary) -> void:
	candidate.restore(data)
	var error := switch_saved_world(candidate, data["world_id"])
	if not error.is_empty():
		ui.show_notice(error)
		return
	speedrun.disarm()
	ui.speedrun_text = ""
	_install_session(candidate, _resume_pose(candidate.world_id, data["player"]))
	var old_paper: Dictionary = data["modules"].get("school.day", {}).get("data", {}).get("seat_card", {})
	if not old_paper.has("proof") and school() != null and investigation() != null and investigation().visible("parking"):
		school().seat_card.recall_counterfoil()
	_restore_loaded_world()
	if exam_flow.resume_paper(): return
	ui.show_notice("已恢复进度；读档不会再次触发交互奖励。")


func _resume_pose(world_id: String, pose: Dictionary) -> Dictionary:
	if not is_instance_valid(router.resident): return pose
	return router.resident.space.resume_pose(world_id, pose)


func _restore_loaded_world() -> void:
	var bag := items()
	if bag != null:
		CampusSpace.resume_ground_items(bag.ground, CampusData.rooms(),router.resident.space if is_instance_valid(router.resident) else null)
	if bag != null and bag.is_bound("phone") and not bag.has("phone"):
		var found := bag.ground.find_custom(func(entry: Dictionary) -> bool: return entry["id"] == "phone")
		if found >= 0: bag.ground.remove_at(found)
		var displaced := bag.restore_bound_phone()
		if not displaced.is_empty():
			var world := session.world_id if _ground_allowed() else initial_world
			var at: Array = (player.capture_pose() if world == session.world_id else campus().default_spawn(world))["position"]
			bag.place_on_ground(displaced["id"], world, Vector3(at[0], at[1], at[2]))
	if atmos() != null and phone() != null:
		atmos().set_seed(phone().run_seed)
	if runscore() != null:
		_runlog.restore(runscore().run, CampusMapMigration.replay(_read_side("runlog_cur.json")))
	if dread() != null:
		dread().set_context(_dread_context())
		dread().enter(session.world_id, true)
		_apply_dread_events()
	if atmos() != null:
		atmos().enter(session.world_id)
	if not player.network_driven and garage() != null and garage().driving():
		_enter_drive()


func pause_game() -> void:
	_set_device_brightness(-1)
	if _death_phase == "dream_wake" or ui.loading() or exam_flow.active(): return
	exam_flow.close_course(false)
	if playtest.recording and session != null and not get_tree().paused:
		playtest.horror.pause()
	if is_instance_valid(lan) and lan.playing():
		lan.pause()
		return
	if opening_busy() or is_instance_valid(maze_flow.cut):
		return
	# Game.pause: no pause menu once dead (a death cannot be saved around).
	if session == null or not session.running or _dead():
		return
	if atmos()!=null:
		atmos().cancel_scene()
		_apply_atmos_events()
		_update_campus_lighting(_campus_world(), 0.0)
	player.enabled = false
	player.clear_input()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.set_mode("pause")
	var detail := investigation_brief()
	if talent() != null and (talent().id != "none" or talent().all_active()): detail += "\n" + talent().pause_text()
	ui.show_pause_detail(detail)


func investigation_brief() -> String:
	var inv := investigation()
	if inv == null: return ""
	inv.set_context(_invest_context())
	var paper := school().seat_card
	var focus := inv.current_focus()
	var last := paper.evidence() if focus == "identity" else ""
	if last.is_empty() and paper.outstanding(): last = paper.entry()
	if last.is_empty() and not inv.recent.is_empty():
		last = String(inv.entries[inv.recent.back()]["text"])
	if last.is_empty(): last = paper.entry()
	if last.is_empty() and focus == "car" and inv.map_destination(focus) == "guard": last = OpeningStory.SIGNATURE
	return inv.goal() + ("\n" + last if not last.is_empty() else "")


func resume_game() -> void:
	if _death_phase == "dream_wake": return
	if is_instance_valid(lan) and lan.playing():
		lan.resume()
		return
	if session == null or not session.running or _dead():
		return
	get_tree().paused = false
	player.enabled = not driving() and not knife_flow.captured() and not _paper_owns_input()
	player.clear_input()
	ui.set_mode("play")
	_resume_mouse()


func _cancel_dream_wake() -> void:
	if is_instance_valid(_dream_wake):
		_dream_wake.cancel()
		_dream_wake.queue_free()
		_dream_wake = null
	if _death_phase == "dream_wake": _death_phase = ""
	_pause_after_dream_wake = false


func _cancel_cinematics() -> void:
	_stop_death_cg()
	_cancel_dream_wake()
	if is_instance_valid(_protection_cue):
		_protection_cue.queue_free()
		_protection_cue = null
	exam_flow.cancel()
	_clear_plane()
	if is_instance_valid(archive_flow): archive_flow.stop()
	if is_instance_valid(rules_dlc_flow): rules_dlc_flow.cancel()
	if is_instance_valid(debug_flow): debug_flow.cancel()
	if is_instance_valid(inception_flow): inception_flow.cancel()
	if is_instance_valid(_lift_crowd_fx):
		_lift_crowd_fx.clear()
	if is_instance_valid(maze_flow):
		maze_flow.cancel()
	if is_instance_valid(debug_panel):
		debug_panel.stop_audition()
	if is_instance_valid(_opening_cut):
		_opening_cut.cancel()
		_opening_cut.queue_free()
	_opening_cut = null
	if is_instance_valid(_ending_cut):
		_ending_cut.cancel()
		_ending_cut.queue_free()
	_ending_cut = null


func return_to_menu() -> void:
	_ground_handoff.clear()
	_clear_pickup_focus()
	if is_instance_valid(_hands): _hands.cancel_action()
	atmosphere_view.clear(self)
	cancel_loading()
	if is_instance_valid(lan) and lan.active(): lan.stop()
	_cancel_cinematics()
	_last_result = {}
	_fake_people_clear()
	_stop_snake(true)
	_close_phone()
	_audio_period = ""
	_reset_sensory()
	if is_instance_valid(_mates_nodes):
		_mates_nodes.queue_free()
	_mates_nodes = null
	_mates_key = ""
	if is_instance_valid(_marks_nodes):
		_marks_nodes.queue_free()
	_marks_nodes = null
	_marks_key = ""
	_clear_plane()
	if is_instance_valid(_gaze_nodes):
		_gaze_nodes.queue_free()
	_gaze_nodes = null
	if speedrun.active():
		var rec_a := _read_speedrun()
		_speedrun_result(speedrun.fail("abandoned", rec_a), rec_a)
	speedrun.disarm()
	ui.speedrun_text = ""
	_leave_drive()
	if is_instance_valid(_visit_nodes):
		_visit_nodes.queue_free()
	_visit_nodes = null
	ui.hide_terminal()
	_close_mic()
	_radio_job = null
	if is_instance_valid(_crowd_nodes):
		_crowd_nodes.queue_free()
	_crowd_nodes = null
	if audio != null:
		audio.stop_all()
	ui.hide_ending()
	ui.show_hiding(false)
	ui.hide_choice()
	ui.hide_death()
	_death_hold = 0.0
	_death_phase = ""
	ui.hide_bag()
	ui.reset_status()
	player.seated = false
	_choice_handler = Callable()
	if session != null:
		_unwire(session)
		session.stop()
	session = null
	player.enabled = false
	player.clear_input()
	player.hide()
	router.clear()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.set_mode("menu")
	ui.set_save_available(saves.exists())
	ui.show_notice("")


func _physics_process(delta: float) -> void:
	if is_instance_valid(lan) and lan.active(): return
	if is_instance_valid(archive_flow) and archive_flow.active(): return
	if is_instance_valid(debug_flow) and debug_flow.blocks_simulation(): return
	if _death_phase == "dream_wake" or ui.loading(): return
	if _choice_left > 0.0 and ui.choice_open():
		_choice_left -= delta
		ui.show_choice_timer(maxf(0.0, _choice_left))
		if _choice_left <= 0.0:
			ui.choice_selected.emit(-2) # timed out: random pick
	if session != null and session.running and not get_tree().paused:
		session.advance(delta, router.current.advances_calendar)
		if school() == null or campus() == null or not campus().knows(session.world_id):
			ui.show_location(_location_name())
		ui.speedrun_text = ("无效 · " if speedrun.run.get("reason", "") != "" else "") + Speedrun.fmt(speedrun.elapsed()) if speedrun.active() and speedrun.run["status"] == "running" else ""
		ui.show_runtime(session.clock.active_seconds)
		_campus_step(delta)
		if days() != null and days().waiting != null:
			_study_fast_forward(delta)
	elif audio != null and ui.menu.visible:
		audio.update(delta, {"menu": true})


# ---- formal campus (features/campus) ----

func _campus_world() -> CampusWorld:
	return router.world_instance() as CampusWorld


func _sync_world(seed_view: bool = true, senses_enabled: bool = true) -> void:
	var world := _campus_world()
	var rules := campus()
	if world != null and rules != null:
		var doors := rules.open_doors()
		if is_instance_valid(router.resident): router.resident.apply_doors(doors)
		if not world.resident: world.apply_doors(doors)
		world.set_player_scene(player.position)
	var lift := elevator()
	if lift != null and is_instance_valid(router.resident):
		router.resident.update_lifts(lift)
		if router.resident.space.contains(session.world_id):
			var frame := router.resident.space.frame(session.world_id)
			if router.coordinate_frame.transform != frame: router.coordinate_frame.transform = frame
	if world != null and lift != null and not world.resident:
		world.apply_lift_doors(lift)
	if world != null and world.broadcast_props != null and broadcast() != null:
		world.broadcast_props.set_fuse(bool(broadcast().b["fuse"]))
	if world != null and world.scene_id == "lab1" and world.observation_props != null and investigation() != null:
		world.observation_props.set_sample(investigation().paper_sample())
	var outside := world
	if world != null and world.resident: outside = router.resident.regions.get("out") as CampusWorld
	if outside != null and outside.scene_id == "out" and school() != null:
		outside.show_west_trial(school().seat_card.trial_stage())
		if outside.banner != null and days() != null:
			var want := days().today(school().day, school().tsec) == "anniversary"
			if want != outside.banner.is_on(): outside.banner.set_on(want)

	if seed_view:
		ui.show_patrol_radar()
		if is_instance_valid(router.resident) and router.resident.visible: router.prefetch(player.position)
		_update_campus_lighting(world, 0.0, senses_enabled)


## Seed the incoming region before its first rendered frame, as well as on every simulation tick.
## Otherwise a night-time crossing briefly shows the new light nodes' default daytime energy.
func _update_campus_lighting(world: CampusWorld, delta: float, senses_enabled: bool = true) -> void:
	if world == null or world.lighting == null or school() == null:
		ui.scene_post().parameter("night_vision", 0.0)
		return
	var primary := world.lighting
	var light_time := primary.time
	var overcast := primary.overcast
	var flash_reduced := settings.get_int("reduce_flash") == 1
	var brightness := float(settings.get_int("bright")) / 100.0
	var post := ui.scene_post()
	var vision := senses_enabled and talent() != null and talent().has("night") and not story().over()
	var crowd := lift_crowd().state if lift_crowd() != null else {}
	var atmosphere := atmos()
	var mods := AtmosModule.light_mods(school().day, school().tsec) if atmosphere != null else {}
	var climate := session.modules.feature(&"school.weather") as CampusWeather
	var exposed := climate.exposed and senses_enabled and not story().over()
	var outside_fog := exposed and climate.active == "fog"
	if outside_fog: mods["fog"] = maxf(2.8, float(mods.get("fog", 1.0)))
	if exposed and climate.active in ["snow", "frost"]: mods["cold"] = minf(0.78, float(mods.get("cold", 1.0)))
	var yard := world if world.scene_id == "out" else null
	if yard == null and world.resident and is_instance_valid(router.resident):
		yard = router.resident.regions.get("out") as CampusWorld
	if yard != null:
		yard.display_snow(player.camera.global_position,climate.snow_level(school().day,school().tsec),CampusData.tier)
	post.weather(climate.exposure / CampusWeather.COLD_SECONDS if exposed else 0.0, float(outside_fog))
	var lamp_scene := String(atmosphere.scene_event().get("room", "")) if atmosphere != null else ""
	var watcher := patrol()
	var weird := anomaly()
	var flicker := watcher.flick if watcher != null else 0.0
	var red := watcher.red if watcher != null else 0.0
	if not flash_reduced and phone()!=null and (weird==null or not weird.is_active()):
		red = maxf(red, phone().warning_light())
	var blackout := weird != null and weird.blackout_now()
	var weather := weird.overcast_target() if weird != null else 0.0
	var regions: Array[CampusWorld] = [world]
	if world.resident: regions = router.resident.view_lighting()
	var garage_depth := router.resident.garage_depth() if world.resident else -1.0
	var shelter := router.resident.light_shelter() if world.resident else -1.0
	var lamps: Array[OmniLight3D] = []
	for region: CampusWorld in regions:
		if region.scene_id == BroadcastProps.ROOM and region.broadcast_props != null and broadcast() != null:
			region.broadcast_props.set_fuse(bool(broadcast().b["fuse"]))
		var light := region.lighting
		light.time = light_time
		light.overcast = overcast
		light.garage_depth = garage_depth
		light.shelter = shelter
		light.reduce_flash = flash_reduced
		light.brightness = brightness
		light.world_normal = post.world_normal
		light.fake_normal = post.fake_normal
		light.gaze = post.gaze_level
		light.night_vision = vision
		light.crowd_state = crowd
		light.atmos_mods = mods
		light.lamp_mul = atmosphere.lamp_mul() if lamp_scene == region.scene_id else {}
		region.update_lighting(delta, school().tsec, player.camera, flicker, red, blackout, weather)
		lamps.append_array(light.room_lights)
		lamps.append_array(light.lamp_pool)
	if world.resident and regions.size() > 1:
		CampusLighting.select_local_lights(lamps, player.camera.global_position, CampusLighting.LOCAL_LIGHT_LIMIT[primary._detail()])
	post.parameter("exposure", primary.post_exposure)
	post.parameter("night_vision", primary.night_vision_strength)


func _door_changed(key: String, open: bool) -> void:
	_hint_cooldown = 0.0
	if is_instance_valid(router.resident):
		for region: CampusWorld in router.resident.regions.values(): region.set_door_open(key, open)
	var world := _campus_world()
	if world != null:
		world.set_door_open(key, open)


func _campus_step(delta: float) -> void:
	var fate := story()
	if fate != null and fate.ended != "":
		return
	if fate != null and fate.dead:
		_death_step(delta)
		return
	if knife_flow.captured():
		knife_flow.step(delta)
		return
	var rules := campus()
	if rules == null or not rules.knows(session.world_id):
		return
	maze_flow.step(delta)
	if _dead():
		return
	# The original module tick resolves a dream before SAN/death settlement. A wake's
	# 90-minute advance must not also receive a frame of ordinary calendar time.
	var calendar_before:=router.current.advances_calendar
	inception_flow.step(delta)
	if _dead(): return
	_school_step(delta, rules, calendar_before)
	if knife_flow.captured() or _dead(): return
	rules_dlc_flow.step(delta)
	_handle_deaths()
	if _dead():
		return
	var lift := elevator()
	if lift != null:
		var stepped := lift.step(delta, session.world_id, player.capture_pose())
		if is_instance_valid(router.resident):
			router.resident.update_lifts(lift)
			if router.resident.space.contains(session.world_id): router.coordinate_frame.transform = router.resident.space.frame(session.world_id)
		_apply_result(stepped)
		for text: String in lift.take_notices():
			ui.show_notice(text)
		var world := _campus_world()
		if world != null:
			world.apply_lift_doors(lift)
		ui.set_lift_close(lift.show_close_button(session.world_id, player.capture_pose()) and not ui.choice_open())
		if player.enabled and Input.is_action_just_pressed("lift_close"):
			_lift_close()
	_lift_crowd_step(delta)
	if not player.enabled:
		if ui.get_node("%Prompt").visible: ui.show_prompt("")
		return
	var crossing := rules.crossing(session.world_id, player.capture_pose())
	if not crossing.is_empty():
		# Never turn a cold doorway into a synchronous load on the gameplay thread. The
		# existing threshold apron keeps the player on valid collision while a late worker
		# catches up; look/input/simulation remain live and the pose is sampled again next tick.
		if router.stream.automatic() and not router.warm(String(crossing["world"])):
			router.prepare(String(crossing["world"]))
		else:
			travel(crossing["world"], crossing["pose"], crossing.get("seamless", true), true)
	_refresh_interaction_prompt(delta)


## One owner for the action label while a campus region is active.
## These priorities match _campus_interact; expensive tile hints remain throttled.
func _refresh_interaction_prompt(delta: float = 0.0) -> void:
	_hint_cooldown -= delta
	if session == null or not player.enabled or _dead():
		_show_immediate_prompt("")
		return
	var rules := campus()
	if rules == null or not rules.knows(session.world_id):
		_show_immediate_prompt(player.focus_prompt())
		return
	if session.world_id in OtherworldBranch.WORLDS:
		_show_immediate_prompt(branch().prompt(session.world_id, player.position))
		return
	if maze_flow.here():
		_show_immediate_prompt(maze_flow.hint())
		return
	if player.hiding:
		_show_immediate_prompt("出来")
		return
	if anomaly() != null and anomaly().near_roster():
		_show_immediate_prompt("那张名单")
		return
	if _plane_interactable():
		_show_immediate_prompt(paper().hint())
		return
	if InventoryModule.is_pack(_ground_focus.get("id", "")) and (player.seated or not player.has_focus()):
		_show_immediate_prompt("背上「%s」" % items().item_name(_ground_focus.id))
		return
	if player.seated:
		var door := rules.aimed_door(session.world_id, player.capture_pose(), CameraMotion.SEATED_EYE)
		if not door.is_empty(): _show_immediate_prompt(rules.door_hint(session.world_id, door))
		else: _show_immediate_prompt("读桌上的名牌" if school().looking_at_card(player.look_pitch()) else "站起来")
		return
	if player.has_focus():
		_show_immediate_prompt(player.focus_prompt())
		return
	if not _ground_focus.is_empty() and items() != null:
		_show_immediate_prompt("拾取「%s」" % items().item_name(_ground_focus["id"]))
		return
	if not _loot_fixture_focus.is_empty():
		_show_immediate_prompt(LootFixtures.action_text(_loot_fixture_focus, items().open_loot_sites.has(_loot_fixture_focus.id)))
		return
	if not _student_drawer_focus.is_empty():
		_show_immediate_prompt("翻找抽屉")
		return
	if _hint_cooldown <= 0.0:
		_hint_cooldown = 0.1
		var radio_hint := rules_dlc_flow.hint()
		if radio_hint=="": radio_hint=knife_flow.hint()
		if radio_hint=="": radio_hint=inception_flow.hint()
		if radio_hint=="" and broadcast()!=null: radio_hint=broadcast().hint()
		if radio_hint == "" and marks() != null:
			marks().set_context(_marks_context())
			radio_hint = marks().box_hint()
		if radio_hint == "" and body() != null:
			body().set_context(_body_context())
			radio_hint = body().hint()
		if radio_hint == "" and tales() != null:
			tales().set_context(_tales_context())
			radio_hint = tales().hint()
		if radio_hint == "" and exchange() != null:
			exchange().set_context(_exchange_context())
			radio_hint = exchange().hint()
		var cooperating := is_instance_valid(lan) and lan.playing()
		var prompt := {"text": radio_hint} if radio_hint != "" else rules.interaction_prompt(session.world_id, player.capture_pose(), cooperating)
		var hint := String(prompt.text)
		if hint == "西小门" and school().seat_card.clearance == 1 and not routes().data_synced: hint = ""
		if hint == "校门" and cooperating and lan.current.get("cyber_unlocked", false): hint = "北门 · 离开校园"
		ui.show_prompt(hint, prompt.get("reading", false))


func _show_immediate_prompt(text: String) -> void:
	_hint_cooldown = 0.0
	ui.show_prompt(text)


func _lift_crowd_step(delta: float) -> void:
	var crowd := lift_crowd()
	var lift := elevator()
	if crowd == null or lift == null:
		return
	_lift_crowd_events()
	if _dead():
		return
	var p: Array = player.capture_pose()["position"]
	var room: Variant = campus().room(session.world_id)
	var w := CampusGeometry.to_world(room,float(p[0]),float(p[2]))
	var here := not crowd.state.is_empty() and session.world_id == String(crowd.state["host"])+str(int(crowd.state["floor"]))
	crowd.tick(delta, lift.lifts, lift.ride, here and lift.in_cabin(session.world_id, w), session.world_id, wuda_kid().reaction_window_mul())
	_lift_crowd_events()
	if not is_instance_valid(_lift_crowd_fx):
		_lift_crowd_fx = LiftCrowdFx.new()
		add_child(_lift_crowd_fx)
	_lift_crowd_fx.update(delta,crowd.state,session.world_id,_campus_world(),lift,audio,_dead(),settings.get_int("reduce_flash")==1)


func _lift_crowd_events() -> void:
	var crowd := lift_crowd()
	for event: Dictionary in crowd.take_events():
		match event["kind"]:
			"notice": ui.show_notice(event["text"])
			"fact": fact(event["fact"])
			"kill":
				kill(event["text"],event["fx"],event["source"])
				if not _dead():
					fact({"kind":"anomaly","phase":"end","id":"crowd","name":"满员","survived":false,"saved":true,"public":false})


func _plane_interactable() -> bool:
	var plane := paper()
	if plane == null or plane.phase() not in ["ground", "wait", "aim"] or player.seated or player.hiding: return false
	plane.set_context(_paper_context())
	return not plane.hint().is_empty()


func _campus_interact() -> void:
	if session != null and not get_tree().paused and _plane_interactable():
		if is_instance_valid(lan) and lan.playing(): lan.send("interact")
		elif paper().use_here(): _apply_paper_events()
		return
	if is_instance_valid(lan) and lan.playing():
		# Only seated players need the desk backpack exception. When standing
		# the server resolves the handle, supplies and dropped units together.
		var ground_index := _ground_pick_index() if player.seated else -1
		if _targeting_pack(ground_index) and not player.hiding and (anomaly() == null or not anomaly().near_roster()):
			lan.send("pickup", {"uid": items().ground[ground_index]["uid"]})
		elif player.seated and not school().exam_now() and school().looking_at_card(player.look_pitch()) and campus().aimed_door(session.world_id, player.capture_pose(), CameraMotion.SEATED_EYE).is_empty() and (anomaly() == null or not anomaly().near_roster()): lan.send("seat_card")
		else: lan.send("interact")
		return
	var rules := campus()
	if session == null or get_tree().paused or rules == null or not rules.knows(session.world_id):
		return
	if rules_dlc_flow.interact(): return
	if knife_flow.captured() or knife_flow.interact() or inception_flow.interact():
		return
	if session.world_id == OtherworldBranch.PATHS:
		maze_flow.use_path()
		return
	if maze_flow.here():
		maze_flow.interact()
		return
	var pose := player.capture_pose()
	var day_rules := school()
	if patrol() != null and bool(patrol().hide["on"]):
		_hide_out()
		return
	var weird := anomaly()
	if weird != null and weird.near_roster():
		var bag_here := items()
		weird.use_roster(bag_here != null and (bag_here.has("pen") or bag_here.has("chalk")))
		return
	var lying := _ground_pick_index() if player.seated else -1
	if _targeting_pack(lying):
		_pick_up_ground(lying)
		return
	# The card lies flat on the player's own desk. Looking up leaves E as stand up.
	if day_rules != null and day_rules.seated:
		var door := rules.aimed_door(session.world_id, pose, CameraMotion.SEATED_EYE)
		if not door.is_empty(): _apply_result(rules.use_door(session.world_id, pose, door))
		elif exam_flow.open_course(): pass
		elif day_rules.looking_at_card(float(pose["pitch"])): _read_seat_card()
		else: _stand_up("我站了起来。")
		return
	var world := _campus_world()
	var pickups := _pickup_entries(items())
	var focused := _aimed_pickup(pickups, world)
	var fixture := _preferred_fixture(world, pickups[focused] if focused >= 0 else {})
	if not fixture.is_empty():
		var opened := items().open_loot_sites.has(fixture.id)
		var handle := LootFixtures.handle_position(fixture, opened)
		var drawer: bool = fixture.type == "drawer"
		items().toggle_loot_fixture(fixture.id)
		_play_hand_action("drawer" if drawer else "door", "", {"position": [handle.x, handle.y, handle.z]})
		audio.play("dread.desk" if drawer else "foley.door")
		world.loot_fixtures.apply(items().open_loot_sites)
		_ground_step(items())
		return
	if focused >= 0:
		_pick_up_world(pickups[focused])
		return
	var student_drawer := _aimed_student_drawer(world)
	if not student_drawer.is_empty():
		_apply_result({"search": student_drawer})
		return
	var radio := broadcast()
	if radio != null:
		radio.set_context(_broadcast_context())
		if radio.use_here():
			_apply_broadcast_events()
			return
	var keepsakes := marks()
	if keepsakes != null:
		keepsakes.set_context(_marks_context())
		if keepsakes.use_box():
			_apply_marks_events()
			return
	var limbs := body()
	if limbs != null:
		limbs.set_context(_body_context())
		if limbs.ask_vault() or limbs.use_clinic():
			_apply_body_events()
			return
	var tale := tales()
	if tale != null:
		tale.set_context(_tales_context())
		if tale.use_here():
			_apply_tales_events()
			return
	var visit := exchange()
	if visit != null:
		visit.set_context(_exchange_context())
		if visit.use_here():
			_apply_exchange_events()
			return
	var lift := elevator()
	var result: Dictionary
	var room: Variant = rules.room(session.world_id)
	var here := CampusGeometry.to_world(room, float(pose["position"][0]), float(pose["position"][2])) if room != null else Vector2.ZERO
	# elevator.js 'interact' hook first: inside a cabin (or a ride room) the panel answers.
	if lift != null and room != null and (session.world_id in ElevatorModule.RIDE_ROOMS or lift.in_cabin(session.world_id, here)):
		result = lift.use_at(session.world_id, here)
	else:
		result = rules.interact_at(session.world_id, pose)
		if result.get("elevator", false) and lift != null:
			result = lift.use_at(session.world_id, here)
	_apply_result(result)


func _apply_result(result: Dictionary, unit: int = 0) -> void:
	if result.is_empty():
		return
	if result.has("charge_phone"):
		phone().set_context(_phone_context())
		ui.show_notice(items().charge_from_bank(phone()))
		_apply_phone_events()
		save_game(true)
		return
	if result.has("use_torch_cell"):
		_battery_prompt(int(result["use_torch_cell"]))
		return
	if result.has("observation"):
		_invest_do(func(inv: InvestigationModule) -> void: inv.observe(result.observation))
		_remember_note("campus:" + String(result.observation["id"]))
		return
	if result.has("hand_action"):
		_play_hand_action(result.hand_action, result.hand_action)
	if result.has("door"):
		var key_item := String(result.door.get("item", ""))
		_play_hand_action("key" if not key_item.is_empty() else "door", key_item, {"door": result.door})
		audio.play("foley.door")
		var dk := String(result["door"]["key"]).rsplit(":", true, 2)
		if atmos() != null and dk.size() == 3:
			atmos().set_context(_atmos_context())
			atmos().door_action(dk[0], int(dk[1]), int(dk[2]), bool(result["door"]["open"]))
	if result.has("choice"):
		_open_choice(result["choice"])
	var text := String(result.get("notice", ""))
	if result.has("toast"):
		text = (text + "\n" if not text.is_empty() else "") + String(result["toast"])
	if result.has("search") and items() != null:
		var col := int(result.search[0])
		var row := int(result.search[1])
		var layout: Dictionary = campus().room(session.world_id)
		if CampusLoot.is_student_desk(layout, col, row) and classmates().occupied(session.world_id, col, row):
			ui.show_notice("我：他坐在这儿。我不能翻他的抽屉。")
			return
		var p := player.position
		if items().start_search(session.world_id, col, row, CampusGeometry.to_world(layout, p.x, p.z)):
			_play_hand_action("drawer", "", {"cell": result.search})
		return
	if result.has("podium") and investigation() != null and CampusGeometry.is_handover_podium(CampusData.campus(), session.world_id, result["podium"]):
		_invest_do(func(inv: InvestigationModule) -> void: inv.notice())
		return
	if result.has("podium") and session.world_id != "teach1":
		text = "我：讲台是空的。"
	if result.has("office_visit"):
		_office_day(true)
		return
	if result.has("office_note") and campus().office.open:
		campus().office.note = true
		ui.show_notice("收起了《写有 SSH 信息的纸条》。背面写着：回机房。")
		save_game(true)
		return
	if result.has("paper_bin"):
		routes().collect_paper()
		_apply_route_events(routes())
		return
	if result.has("identity_gap"):
		items().search_identity("gap")
		_record_identity_cards()
		save_game(true)
		return
	if result.has("terminal") and routes() != null:
		var bag_t := items()
		var scene := session.world_id
		if scene == "admin3":
			if routes().hacked and not routes().data_synced:
				_open_admin_form()
				return
			routes().use_data(scene)
		else:
			var usb := bag_t != null and bag_t.has("usb")
			routes().use_terminal(scene, usb or (talent() != null and talent().has("code")), school().day, usb, InventoryModule.IDENTITY_ITEMS.filter(bag_t.has))
		_apply_route_events(routes(), {"cell": result.cell} if result.has("cell") else {})
		return
	if result.has("gate") and routes() != null:
		routes().use_gate(String(result["gate"]), school().day, school().seat_card)
		_apply_route_events(routes())
		return
	if result.has("facility") and phone() != null and session.world_id == "lab3" and String(result["facility"][0]) in ["n", "K"]:
		var lab: Dictionary = campus().room("lab3")
		var tile := CampusGeometry.tile_center(lab, int(result["facility"][1]), int(result["facility"][2]))
		phone().set_context(_phone_context())
		phone().computer_menu(tile.x, tile.y, campus().office)
		_apply_phone_events()
		return
	if result.has("phone") and phone() != null:
		_open_phone()
		return
	if result.has("facility") and facilities() != null:
		if String(result["facility"][0]) in ["B","G"] and routes().open_stall(session.world_id):
			facilities().spots["stall"] = true
			_apply_route_events(routes())
			return
		var fac := facilities()
		var use_here := func() -> void:
			fac.set_context(_facility_context())
			fac.use(campus().room(session.world_id), String(result["facility"][0]), int(result["facility"][1]), int(result["facility"][2]))
			_apply_facility_events()
		var ch := String(result["facility"][0])
		var inv2 := investigation()
		if inv2 != null and ch == "M":
			inv2.set_context(_invest_context())
			if inv2.supply_offer(session.world_id):
				_supply_after = use_here
				_apply_invest_events()
				return
		use_here.call()
		if inv2 != null and ch == "k" and session.world_id == "guard1":
			inv2.set_context(_invest_context())
			if inv2.supply_offer(session.world_id):
				_apply_invest_events()
		return
	if result.has("rest") and facilities() != null:
		facilities().set_context(_facility_context())
		facilities().rest(String(result["rest"]))
		_apply_facility_events()
		return
	if result.has("facility_item") and facilities() != null:
		facilities().set_context(_facility_context())
		facilities().use_item(String(result["facility_item"]))
		_apply_facility_events()
		return
	if result.has("chalk") and marks() != null:
		marks().set_context(_marks_context())
		marks().use_chalk()
		_apply_marks_events()
		return
	if result.has("medkit") and body() != null:
		body().set_context(_body_context())
		body().use_medkit(unit)
		_apply_body_events()
		return
	if result.has("leave") and school() != null:
		if school().use_leave() and items() != null:
			items().remove("leave", unit)
		for line: String in school().take_notices():
			ui.show_notice(line)
		return
	if result.has("car") and garage() != null:
		garage().set_context(_garage_context())
		garage().inspect_car(int(result["car"][0]), int(result["car"][1]))
		_apply_garage_events()
		return
	if result.has("car_key") and garage() != null:
		_record({"id": "carKey", "text": "钥匙环刻着车牌「%s」。在车位前看车牌，再试钥匙。" % garage().key_label(), "kind": "事实", "source": "车钥匙"})
		ui.show_notice("我：钥匙环刻着「%s」。要去车位前核对。" % garage().key_label())
		return
	if result.has("coin") and garage() != null:
		garage().set_context(_garage_context())
		if garage().throw_coin() and items() != null:
			items().remove("coin")
		_apply_garage_events()
		return
	if result.has("trash") and routes() != null:
		routes().use_trash(session.world_id, school().day)
		_apply_route_events(routes())
		return
	if result.has("hide") and patrol() != null:
		_hide_in(int(result["hide"][0]), int(result["hide"][1]))
		return
	if result.has("seat") and school() != null:
		var sat := school().sit(session.world_id, int(result["seat"][0]), int(result["seat"][1]))
		if not sat.is_empty():
			player.seated = true
			player.restore_pose(sat["pose"])
			ui.show_notice(sat["notice"])
		return
	if result.has("san") and school() != null:
		school().change_san(float(result["san"]), 0.0)
	if result.has("maze_enter"):
		maze_flow.begin_entry()
		return
	if result.has("travel"):
		travel(result["travel"]["world"], result["travel"]["pose"], bool(result["travel"].get("seamless", false)), true)
	if not text.is_empty():
		ui.show_notice(text)


func _stand_up(text: String = "") -> void:
	var day_rules := school()
	if day_rules == null:
		return
	var stood := day_rules.stand_up()
	player.seated = false
	_hint_cooldown = 0.0
	if stood.has("pose"):
		var pose: Dictionary = stood["pose"]
		pose["yaw"] = player.capture_pose()["yaw"]
		pose["pitch"] = player.capture_pose()["pitch"]
		player.place(pose)
	if not text.is_empty():
		ui.show_notice(text)


func _school_step(delta: float, rules: CampusModule, advance_calendar: bool = true) -> void:
	var day_rules := school()
	if day_rules == null:
		return
	var kid_line := wuda_kid().tick(delta)
	if kid_line!="": ui.show_notice(kid_line)
	if driving():
		if patrol() != null: patrol().suspend_nightmare()
		_drive_step(delta)
		return
	if day_rules.seated and player.wants_move():
		_stand_up()
	var watcher := patrol()
	var bag := items()
	var pill_san := 0.0
	var snack := false
	if bag != null:
		_item_keys(bag)
		pill_san = bag.step(delta)
		snack = bag.snack_active()
		var room_here: Variant = rules.room(session.world_id)
		var here: Array = player.capture_pose()["position"]
		if _dead() or player.seated or player.hiding:
			bag.cancel_search()
		else:
			bag.search_tick(60.0 if debug_flow.instant_search else delta, session.world_id, CampusGeometry.to_world(room_here, float(here[0]), float(here[2])))
		_record_identity_cards()
		for text: String in bag.take_notices():
			ui.show_notice(text)
		ui.show_search(bag.search_progress())
		player.speed_multiplier = bag.weight_speed() * (1.5 if snack else 1.0) * (body().speed_mul() if body() != null else 1.0) * (2.6 if debug_flow.fast else 1.0)
		player.camera.get_node("Torch").visible = bag.torch_on
		var hot_names := bag.hot_names()
		ui.show_hot("1 · %s    2 · %s" % hot_names, bag.hot, hot_names)
		_ground_step(bag)
	var pose := player.capture_pose()
	var room: Variant = rules.room(session.world_id)
	var p: Array = pose["position"]
	var world_at := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var hiding_now: bool = watcher != null and bool(watcher.hide["on"])
	player.hiding = hiding_now
	if watcher != null:
		watcher.set_context(_patrol_context(room, pose))
	var weird_now := anomaly()
	var clock_before := day_rules.game_clock()
	day_rules.step(delta, {"anomaly_active": weird_now != null and weird_now.is_active(), "hiding": hiding_now, "patrol_threat": watcher != null and watcher.local_threat(), "world_id": session.world_id, "w": world_at,
		"height": float(p[1]), "moving": player.moving, "running": player.sprinting, "calendar": router.current.advances_calendar and advance_calendar,
		"ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])), "pitch": float(pose["pitch"]),
		"can_stand": _can_stand.bind(room, float(p[1])), "line_clear": _line_clear.bind(room), "snack": snack, "pill_san": pill_san, "weight_recovery": bag.weight_recovery() if bag != null else 1.0})
	exam_flow.update_course(-1.0, false)
	var game_minutes := maxf(0.0, day_rules.game_clock() - clock_before)
	if bag != null: bag.drain_torch(game_minutes)
	var climate := session.modules.feature(&"school.weather") as CampusWeather
	if weird_now != null: weird_now.set_context(_anomaly_context(room, pose))
	var weather_death := climate.step(day_rules, delta, session.world_id == "out" and (weird_now == null or not weird_now.under_roof()), bag != null and bag.coat_on)
	player.speed_multiplier *= climate.speed()
	player.traction = climate.traction()
	if not weather_death.is_empty():
		kill(CampusWeather.death_line(weather_death), weather_death, weather_death)
		if story().over(): return
	var world := _campus_world()
	if world != null:
		world.set_player_scene(Vector3(float(p[0]), float(p[1]), float(p[2])))
		world.show_silhouettes(day_rules.inspection_points(), room, float(p[1]))
	player.can_sprint = day_rules.can_run(snack) and (body() == null or body().can_run())
	_patrol_step(delta, watcher, day_rules, room, pose)
	if _dead() or knife_flow.captured():
		return
	_locker_overstay_step(delta, watcher, day_rules)
	_routes_step(delta)
	if story().over():
		return
	_garage_step(delta, room, pose)
	if story().dead or story().over():
		return
	_facility_step()
	_broadcast_step(delta)
	if story().dead or story().over():
		return
	_phone_step(delta, game_minutes)
	if story().dead or story().over():
		return
	if story().dead or story().over():
		return
	_body_step(delta)
	if story().dead or story().over():
		return
	_exchange_step(delta)
	if story().dead or story().over():
		return
	_day_step(delta)
	if story().dead or story().over():
		return
	_tales_step(delta)
	if story().dead or story().over():
		return
	_gaze_step(delta)
	if story().dead or story().over():
		return
	_paper_step(delta)
	_show_marks()
	_classmates_step(delta)
	_sensory_step(delta)
	_dread_step(delta)
	_atmos_step(delta)
	_mono_step(delta)
	_explore_step(delta)
	_score_step(delta)
	_anomaly_step(delta, day_rules, room, pose)
	_audio_step(delta, watcher, day_rules, room, p)
	_progress_step(watcher, day_rules, weird_now)
	for text: String in day_rules.take_notices():
		ui.show_notice(text)
	var frozen := not router.current.advances_calendar
	var period := day_rules.period_text(frozen)
	var tale_now := tales()
	if tale_now != null and not frozen and not day_rules.inspection_active() and not day_rules.inspection_upcoming() and tale_now.checkup_period() != "":
		period = tale_now.checkup_period()
	if watcher != null and bool(watcher.pat["permanent"]) and not frozen:
		period += " · 持续追踪"
	ui.show_status(day_rules.place_name(session.world_id, float(p[1]), world_at), period, day_rules.period_class(frozen), "??:??" if inception_flow.here() else ("???" if maze_flow.here() else day_rules.clock_text(bag != null and bag.has_clock())))
	ui.show_pressure(day_rules.san, watcher != null and watcher.local_chase())
	ui.show_sprint_available(player.can_sprint)
	ui.show_stamina(day_rules.stam, day_rules.stamina_max(), day_rules.tired)
	var lit := _campus_world()
	_update_campus_lighting(lit, delta)
	_present_patrol(lit, _patrol_view() if watcher != null and watcher.figure_visible() else {}, delta)
	if lit != null:
		var weird_light := anomaly()
		if weird_light != null and lit.anomaly_fx != null:
			var cam_pos := player.scene_camera_transform().origin
			var fwd := -player.scene_camera_transform().basis.z
			lit.anomaly_fx.update(delta, weird_light.an, room, session.world_id, Vector3(cam_pos.x, float(p[1]), cam_pos.z), Vector2(fwd.x, fwd.z), cam_pos, story().diff == "hard", session.character_id)


## Put the authoritative patrol pose in the local player's region frame, including across floors.
func _patrol_view() -> Dictionary:
	var watcher := patrol()
	if watcher == null or watcher.pat["state"] != "walk" or watcher.pat["transition"] != null:
		return {}
	var look := watcher.look_point()
	return _patrol_view_at(String(watcher.pat["room"]), Vector2(watcher.pat["x"], watcher.pat["y"]),
		float(watcher.pat["fy"]), Vector2(look["x"], look["y"]), String(watcher.pat["behavior"]))


func _patrol_view_at(source: String, point: Vector2, height: float, look: Vector2, behavior: String) -> Dictionary:
	var viewer := session.world_id
	var frame := Transform3D.IDENTITY
	if source != viewer:
		if not router.same_space(source, viewer):
			return {}
		var space: CampusSpace = router.resident.space
		frame = space.frame(viewer).affine_inverse() * space.frame(source)
	var room: Variant = campus().room(source)
	var at := CampusGeometry.to_scene(room, point)
	var toward := CampusGeometry.to_scene(room, look)
	return {"position": frame * Vector3(at.x, height, at.y), "look": frame * Vector3(toward.x, height, toward.y), "behavior": behavior}


func _present_patrol(world: CampusWorld, normal_view: Dictionary, delta: float, senses_enabled: bool = true) -> void:
	var view := normal_view
	var sensed := false
	if world != null and senses_enabled and talent() != null and talent().has("ear"):
		var target := view
		if target.is_empty(): target = lan.patrol_view() if is_instance_valid(lan) and lan.playing() else _patrol_view()
		if not target.is_empty():
			var offset: Vector3 = target["position"] - player.position
			if offset.length_squared() <= TalentModule.PATROL_SENSE_METRES ** 2:
				sensed = true
				view = target
				ui.show_patrol_radar(Basis(Vector3.UP, -player.rotation.y) * offset)
	if not sensed:
		ui.show_patrol_radar()
	if world == null:
		return
	if view.is_empty():
		world.show_patrol(false, Vector2.ZERO, 0.0, Vector3.ZERO)
	else:
		var at: Vector3 = view["position"]
		world.show_patrol(true, Vector2(at.x, at.z), at.y, view["look"], String(view["behavior"]), delta, sensed)


## canStand (world.js): is there room for the body (radius 3 units) at this old world point?
func _can_stand(w: Vector2, room: Variant, height: float) -> bool:
	var world := _campus_world()
	if world == null:
		return false
	var s := CampusGeometry.to_scene(room, w)
	var shape := SphereShape3D.new()
	shape.radius = CampusGeometry.PRAD * CampusGeometry.U2M
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	query.transform = Transform3D(Basis(), world.to_global(Vector3(s.x, height + 0.9, s.y)))
	return world.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## inspection.js lineClear: indoors walls and closed doors on the tile grid; outdoors solid obstacles.
func _line_clear(a: Vector2, b: Vector2, room: Variant) -> bool:
	var n := int(ceil(a.distance_to(b) / 3.0))
	var rules := campus()
	for i in range(1, n):
		var p := a.lerp(b, float(i) / n)
		if room != null:
			var ch := CampusGeometry.tile_at(room, p)
			if ch == "#":
				return false
			if ch == "=":
				var c := int(floor((p.x - float(room["ox"])) / float(room["tw"])))
				var r := int(floor((p.y - float(room["oy"])) / float(room["th"])))
				if not rules.is_open(CampusGeometry.door_key(room, c, r)):
					return false
		elif not _can_stand_point(p):
			return false
	return true


func _can_stand_point(w: Vector2) -> bool:
	var world := _campus_world()
	if world == null:
		return true
	var s := CampusGeometry.to_scene(null, w)
	var query := PhysicsPointQueryParameters3D.new()
	query.position = Vector3(s.x, CampusGeometry.outdoor_height(CampusData.layout("out"), s) + 1.0, s.y)
	query.collision_mask = 1
	return world.get_world_3d().direct_space_state.intersect_point(query, 1).is_empty()


func _item_keys(bag: InventoryModule) -> void:
	if player.editing_text():
		return
	if Input.is_action_just_pressed("bag"):
		if ui.bag_open():
			_close_bag()
		elif player.enabled or knife_flow.captured():
			_open_bag()
	if not player.enabled and not knife_flow.captured():
		return
	var tsec := school().tsec if school() != null else 0.0
	if Input.is_action_just_pressed("torch"):
		if not bag.has("torch"):
			ui.show_notice("没有手电筒")
		else:
			_apply_result(bag.use("torch", tsec))
	for i in 2:
		if Input.is_action_just_pressed("hot_%d" % (i + 1)):
			if bag.hot[i]!=null and knife_flow.use(String(bag.hot[i]),"hot"): continue
			if bag.hot[i]!=null and inception_flow.use(String(bag.hot[i])): continue
			if bag.hot[i] == null or not maze_flow.intercept_item(String(bag.hot[i])):
				var unit := bag.hot_unit(i)
				_apply_result(bag.use_hot(i, tsec), unit)


func _bag_entries() -> Array:
	var bag := items()
	var out: Array = []
	var owned: Dictionary = lan.current.get("items", {}) if is_instance_valid(lan) and lan.playing() else {}
	var units: Dictionary = lan.current.get("item_units", {}) if is_instance_valid(lan) and lan.playing() else {}
	for id: String in bag.bag:
		if out.any(func(entry: Dictionary) -> bool: return entry["id"] == id): continue
		var label := bag.item_name(id)
		if id == "torch": label += " · %.0f%%" % bag.battery(id) + (" · 开着" if bag.torch_on else "")
		elif id == "power_bank": label += " · %.0f / 200 点" % bag.battery(id)
		elif id == "brolly" and bag.brolly_up: label += " · 撑开着"
		elif id == "coat" and bag.coat_on: label += " · 穿着"
		out.append({"id": id, "name": label,
			"short": bag.item_name(id), "count": bag.count(id), "text": bag.item_text(id), "hot": bag.hot.find(id), "bound": bag.is_bound(id),
			"uid": owned.get(id, ""), "unit_uids": units.get(id, [])})
	return out


func _touch_torch() -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.send("item", {"item": "torch"})
		return
	if is_instance_valid(debug_flow) and debug_flow.blocks_simulation(): return
	if session == null or not player.enabled or story().over():
		return
	if not items().has("torch"):
		ui.show_notice("没有手电筒")
	else:
		_apply_result(items().use("torch",school().tsec))


func _torch_charge() -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.send("torch_charge")
		return
	if story().over(): return
	phone().set_context(_phone_context())
	ui.show_bag_notice(items().charge_from_phone(phone()))
	_apply_phone_events()
	_show_bag_contents()
	save_game(true)


func _battery_prompt(unit: int) -> void:
	var bag := items()
	if not bag.has("torch") or bag.battery("torch") >= 100.0:
		ui.show_notice("需要一把未充满的手电筒。")
		return
	if bag.battery("torch") <= 90.0:
		_install_battery(unit)
		return
	_choice_handler = func(index: int) -> void:
		if index == 0: _install_battery(unit)
	_lock_document()
	ui.show_choice("手电剩余充电空间不足 10 点。仍然更换电池？", ["使用电池", "返回"])


func _install_battery(unit: int) -> void:
	if items().use_battery(unit):
		ui.show_notice("手电电量 %.1f%%。" % items().battery("torch"))
		save_game(true)


func _touch_hot(index: int) -> void:
	if is_instance_valid(lan) and lan.playing():
		if index in [0, 1] and items().hot[index] != null:
			var id := String(items().hot[index])
			lan.send("item", {"item": id, "source": "hot", "uid": _bag_unit_uid(id, items().hot_unit(index))})
		return
	if is_instance_valid(debug_flow) and debug_flow.blocks_simulation(): return
	if session==null or get_tree().paused or story().over() or (not player.enabled and not knife_flow.captured()):
		return
	if index in [0,1] and items().hot[index]!=null and knife_flow.use(String(items().hot[index]),"hot"):
		return
	if index in [0,1] and items().hot[index]!=null and inception_flow.use(String(items().hot[index])): return
	if session != null and player.enabled and not story().over():
		var unit := items().hot_unit(index)
		_apply_result(items().use_hot(index,school().tsec), unit)


func _read_seat_card() -> void:
	var rules := school()
	var room := campus().room(session.world_id) as Dictionary
	var here := CampusGeometry.to_world(room, player.position.x, player.position.z)
	var offer := rules.read_seat_card(session.world_id, here)
	if offer.is_empty():
		ui.show_notice("坐回自己的座位，才够得着桌上的名牌。")
		return
	_play_hand_action("card", "seat_card")
	var inv := investigation()
	if inv != null:
		inv.set_context(_invest_context())
		if inv.open_desk(): _apply_invest_events()
	_choice_count += 1
	var mine := _choice_count
	_choice_handler = func(index: int) -> void:
		if mine != _choice_count or index != 0 or not offer.has("target"): return
		var at := CampusGeometry.to_world(campus().room(session.world_id), player.position.x, player.position.z)
		var answer := rules.sign_seat_card(session.world_id, at, offer["target"], offer["leave"])
		save_game(true)
		ui.show_notice(answer)
	_lock_document()
	ui.show_choice(offer["text"], offer["labels"], false)


func _touch_primary(action: String) -> void:
	if session == null or ui._mode != "play" or ui.loading() or opening_busy() or story().over(): return
	if is_instance_valid(debug_flow) and debug_flow.blocks_simulation(): return
	if ui.choice_open() or ui.bag_open() or ui.notes_open() or phone_open(): return
	if action == "bag" and (player.enabled or knife_flow.captured()):
		_open_bag()
	elif action == "lesson" and player.enabled and not player.editing_text() and days() != null:
		if not school().seated and days().waiting == null:
			ui.show_notice("上课时回到自己的座位，再进行课堂互动。")
			return
		_lesson_press()


func _open_manual() -> void:
	if is_instance_valid(debug_flow) and debug_flow.blocks_simulation(): return
	if knife_flow.captured() and not story().over():
		_open_bag()
		return
	if session == null or not player.enabled or story().over() or opening_busy() or ui.loading():
		return
	_show_notes()


func _load_memory() -> void:
	if not _memory_loaded:
		_memory_loaded = true
		recollection.restore(_read_side("recollection.json"))


func remember(id: String, body_text: String, source: String, day: int) -> void:
	if not Recollection.PIECES.has(id): return
	_load_memory()
	if recollection.discover(id, body_text, source, day, int(Time.get_unix_time_from_system())):
		_write_side("recollection.json", recollection.capture())


func _remember_note(id: String) -> void:
	var row: Dictionary = investigation().entries.get(id, {})
	if not row.is_empty(): remember(id, row["text"], row["source"], int(row["day"]))


func _handbook_action(action: String) -> void:
	if action.begins_with("memory:"):
		if recollection.connect_piece(action.trim_prefix("memory:")):
			_write_side("recollection.json", recollection.capture())
			_show_notes()
		else:
			ui.show_notice("这份记录应该放在时间线的其他位置。")
		return
	if ui._mode != "play" or session == null or story().over(): return
	ui.notes_panel.hide()
	if action == "bag":
		_open_bag()
		return
	if action == "map":
		_show_map()
		if not is_instance_valid(ui.map_panel) or not ui.map_panel.visible: _close_document()
		return
	if is_instance_valid(lan) and lan.playing():
		lan.send(action)
		_close_document()
		return
	match action:
		"lesson": _lesson_press()
		"think":
			facilities().set_context(_facility_context())
			facilities().think()
			_apply_facility_events()
		"seat_card": _read_seat_card()
	if not ui.choice_open() and not ui.bag_open(): _close_document()


func _open_bag() -> void:
	if is_instance_valid(debug_flow) and debug_flow.blocks_simulation(): return
	_lock_document()
	_show_bag_contents()


func _show_bag_contents() -> void:
	var bag := items()
	if bag != null: ui.show_bag(_bag_entries(), bag.capacity(), bag.placements(), bag.worn_pack, bag.extra_pocket())


func _move_bag_stack(key: String, cell: int, rotated: bool) -> void:
	if is_instance_valid(lan) and lan.playing():
		var id := BagPacking.item_id(key)
		var unit := int(key.get_slice(":", 1))
		lan.send("bag_move", {"item": id, "uid": _bag_unit_uid(id, unit), "cell": cell, "rotated": rotated})
		return
	var bag := items()
	if bag == null or not ui.bag_open(): return
	if bag.move_stack(key, cell, rotated): _show_bag_contents()
	else: ui.show_bag_notice("这里放不下。")


func _sort_bag() -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.send("bag_sort")
		return
	var bag := items()
	if bag == null or not ui.bag_open(): return
	bag.sort_grid()
	_show_bag_contents()


func _close_bag() -> void:
	ui.hide_bag()
	if session != null and session.running and not get_tree().paused:
		player.enabled = not driving() and not knife_flow.captured() and not _paper_owns_input()
		_resume_mouse()


func _use_item(id: String) -> void:
	var unit := ui.bag_selected_unit() if ui.bag_open() and ui.bag_selected() == id else 0
	if is_instance_valid(lan) and lan.playing():
		ui.hide_bag()
		lan.send("item", {"item": id, "uid": _bag_unit_uid(id, unit)})
		return
	var bag := items()
	if bag == null:
		return
	if knife_flow.use(id):
		if ui.bag_open(): _show_bag_contents()
		return
	_close_bag()
	if maze_flow.intercept_item(id) or inception_flow.use(id):
		return
	_apply_result(bag.use(id, school().tsec if school() != null else 0.0, unit), unit)


func _bag_unit_uid(id: String, unit: int) -> String:
	var uids: Array = lan.current.get("item_units", {}).get(id, [])
	if unit >= 0 and unit < uids.size(): return String(uids[unit])
	return String(lan.current.get("items", {}).get(id, "")) if unit == 0 and uids.is_empty() else ""


func _drop_item(id: String) -> void:
	var unit := ui.bag_selected_unit() if ui.bag_open() and ui.bag_selected() == id else 0
	if is_instance_valid(lan) and lan.playing():
		lan.send("drop", {"item": id, "uid": _bag_unit_uid(id, unit)})
		return
	var bag := items()
	if bag == null or _dead():
		return
	if bag.is_bound(id):
		ui.show_bag_notice("这部手机是科技党的随身物品，始终占用一个携带位置。")
		return
	if not bag.has(id): return
	var world := _campus_world()
	if world == null or not _ground_allowed():
		ui.show_bag_notice("这里放不稳物品，回到校园地面再丢弃。")
		return
	var pose := player.capture_pose()
	var room: Variant = campus().room(session.world_id)
	var at := CampusGeometry.to_world(room, player.position.x, player.position.z)
	var offering := routes().can_offer_item(room, at, school().tsec)
	var site := {}
	if not offering:
		if bag.ground.size() >= InventoryModule.GROUND_MAX:
			ui.show_bag_notice("地上的物品已满，先拾回一件。")
			return
		site = world.drop_site(pose, school().seated_anchor(true))
		if site.is_empty():
			ui.show_bag_notice("脚边没有可放置的地面。")
			return
	var charge := bag.battery(id)
	if not bag.drop(id, unit): return
	_play_hand_action("drop", id, {} if offering else {"position": site.pose.position})
	if id in ["coil", "lens", "vial"] and facilities() != null:
		facilities().flags[id] = false
	for line: String in bag.take_notices(): ui.show_bag_notice(line)
	if offering:
		routes().offer_item(room, at, school().tsec, school().day)
		_apply_route_events(routes())
	else:
		var pos: Array = site.pose.position
		bag.place_on_ground(id, session.world_id, Vector3(pos[0], pos[1], pos[2]), 1, charge)
		_ground_step(bag)
	_show_bag_contents()


func _choose_pack(item: String) -> void:
	if not ui.bag_open() or _dead() or knife_flow.captured(): return
	var bag := items()
	var unit := ui.bag_selected_unit()
	var local := is_instance_valid(lan) and lan.playing()
	var space: CampusSpace = router.resident.space if is_instance_valid(router.resident) else null
	var targets: Array[Dictionary] = []
	var names: Array[String] = []
	var region := _campus_world()
	for entry: Dictionary in CooperativeGround.local_entries(bag.ground, session.world_id, space):
		if not InventoryModule.is_pack(entry["id"]): continue
		if local and entry.get("pack_owner", lan.network.local_id) != lan.network.local_id: continue
		var at := Vector3(entry["x"], entry["y"], entry["z"])
		if Vector2(at.x - player.position.x, at.z - player.position.z).length() > InventoryModule.PICK_REACH \
			or absf(at.y - player.position.y) > InventoryModule.PICK_RISE: continue
		if region != null and not region.ground_visible(player.scene_camera_transform().origin, at): continue
		if not bag.pack_target_error(entry, item, unit).is_empty(): continue
		var used := 0
		var capacity := InventoryModule.capacity_for(entry["id"])
		var positions: Dictionary = entry.get("contents", {}).get("positions", {})
		for key: String in positions:
			var size := BagPacking.cell_size(key, positions[key][1], capacity)
			if int(positions[key][0]) < capacity: used += size.x * size.y
		names.append("%s · %d / %d 格 · %.1f 米" % [bag.item_name(entry["id"]), used, capacity, player.position.distance_to(at)])
		targets.append({"entry": bag.ground[entry["index"]], "index": entry["index"]})
	if targets.is_empty():
		ui.show_bag_notice("附近没有可访问的目标书包。")
		return
	ui.choose_bag_target(names, func(index: int) -> void:
		var target := targets[index]
		if local:
			lan.send("pack_store", {"item": item, "uid": _bag_unit_uid(item, unit), "pack": target.entry["uid"]})
			return
		if int(target.index) >= bag.ground.size() or bag.ground[target.index] != target.entry:
			ui.show_bag_notice("目标书包已不在原处。")
			return
		var why := bag.transfer_into_pack(target.entry, item, unit)
		if why.is_empty():
			if item == "phone": target.entry["phone_device"] = phone().device.duplicate(true)
			_show_bag_contents()
			save_game(true)
		ui.show_bag_notice("已把物品转移到目标书包。" if why.is_empty() else why))


func _put_down_pack() -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.send("pack_drop")
		return
	var bag := items()
	if bag == null or not ui.bag_open() or bag.worn_pack.is_empty() or _dead() or knife_flow.captured(): return
	var world := _campus_world()
	if world == null or not _ground_allowed():
		ui.show_bag_notice("回到校园地面再放下书包。")
		return
	if bag.ground.size() >= InventoryModule.GROUND_MAX:
		ui.show_bag_notice("地上放不下了。先拾回一件物品。")
		return
	var site := _pack_floor_site()
	if site.is_empty():
		ui.show_bag_notice("脚边没有可放置书包的地面。")
		return
	var at: Array = site.pose.position
	var change := bag.take_off_pack(session.world_id, Vector3(at[0], at[1], at[2]))
	if change.is_empty():
		for text: String in bag.take_notices(): ui.show_bag_notice(text)
		return
	if change.entry.contents.bag.has("phone"): change.entry["phone_device"] = phone().device.duplicate(true)
	bag.ground.append(change.entry)
	_ground_step(bag)
	_show_bag_contents()
	ui.show_bag_notice("书包留在脚边。随身只剩双手里的物品。")


func _pack_floor_site() -> Dictionary:
	var world := _campus_world()
	if world == null or not _ground_allowed(): return {}
	return world.drop_site(player.capture_pose(), school().seated_anchor(true), true, items().ground)


# ---- campus loot and dropped items ----

var _ground_focus := {}
var _loot_fixture_focus := {}
var _student_drawer_focus := []
var _ground_handoff := {}


## The handle may be a direct reference to an entry in CampusData's cached
## layout. Release our references without clearing the shared dictionaries.
func _clear_pickup_focus() -> void:
	_ground_focus = {}
	_loot_fixture_focus = {}
	_student_drawer_focus = []


## Only ordinary scenes keep what is put down; moving cabins, the maze and dreams are rebuilt or left for good.
func _ground_allowed() -> bool:
	var rules := campus()
	return session != null and rules != null and rules.knows(session.world_id) and not maze_flow.here() and not inception_flow.here() \
		and not session.world_id in ElevatorModule.RIDE_ROOMS and not driving()


func _pickup_entries(bag: InventoryModule) -> Array:
	if bag == null or not _ground_allowed(): return []
	if is_instance_valid(lan) and lan.playing():
		var space: CampusSpace = router.resident.space if is_instance_valid(router.resident) else null
		return bag.pickup_entries(session.world_id, space)
	bag.stock_room(session.world_id)
	return bag.pickup_entries(session.world_id)


func _aimed_pickup(entries: Array, world: CampusWorld) -> int:
	if world == null or _dead() or player.seated or player.hiding: return -1
	var eye := player.scene_camera_transform()
	return CooperativeGround.target(entries, player.position, eye.origin, -eye.basis.z, world.ground_visible)


func _preferred_fixture(world: CampusWorld, item: Dictionary) -> Dictionary:
	if world == null or world.loot_fixtures == null or _dead() or player.seated or player.hiding: return {}
	var eye := player.scene_camera_transform()
	var look := -eye.basis.z
	var site := world.loot_fixtures.target(player.position, eye.origin, look, world.ground_visible)
	if site.is_empty(): return {}
	return site if LootFixtures.prefers_handle(site, items().open_loot_sites.has(site.id), eye.origin, look, item) else {}


func _aimed_student_drawer(world: CampusWorld) -> Array:
	if world == null or items() == null or _dead() or player.seated or player.hiding: return []
	var eye := player.scene_camera_transform()
	return items().target_student_drawer(session.world_id, player.position, eye.origin, -eye.basis.z,
		world.ground_visible, campus().seat_query)


func _ground_pick_index() -> int:
	var bag := items()
	var world := _campus_world()
	if bag == null or world == null or not _ground_allowed() or _dead(): return -1
	var space: CampusSpace = router.resident.space if is_instance_valid(lan) and lan.playing() and is_instance_valid(router.resident) else null
	var entries := CooperativeGround.local_entries(bag.ground, session.world_id, space)
	var eye := player.scene_camera_transform()
	var selected := CooperativeGround.target(entries, player.position, eye.origin, -eye.basis.z, world.ground_visible)
	return int(entries[selected].index) if selected >= 0 else -1


func _targeting_pack(index: int) -> bool:
	var bag := items()
	return bag != null and index >= 0 and index < bag.ground.size() and InventoryModule.is_pack(bag.ground[index]["id"])


func _ground_step(bag: InventoryModule) -> void:
	var world := _campus_world()
	if world != null and world.loot_fixtures != null: world.loot_fixtures.apply(bag.open_loot_sites)
	var entries := _pickup_entries(bag)
	var selected := _aimed_pickup(entries, world)
	if player.seated:
		var index := _ground_pick_index()
		if _targeting_pack(index):
			selected = entries.find_custom(func(entry: Dictionary) -> bool: return entry.get("index", -1) == index)
	_ground_focus = entries[selected] if selected >= 0 else {}
	_loot_fixture_focus = _preferred_fixture(world, _ground_focus) if _ground_allowed() else {}
	if not _loot_fixture_focus.is_empty():
		_ground_focus = {}
		selected = -1
	_student_drawer_focus = _aimed_student_drawer(world) if _ground_allowed() and _ground_focus.is_empty() and _loot_fixture_focus.is_empty() else []
	if world != null: _show_ground(world, entries, selected)


## Inventory and collision change at confirmation. The one unit in the local
## hand changes visibility on the animation's grip/release frame.
func _show_ground(world: CampusWorld, list: Array, focus: int) -> void:
	if _ground_handoff.is_empty() or _ground_handoff.world != session.world_id:
		world.sync_ground_items(list, focus)
		return
	var point: Vector3 = _ground_handoff.point
	var unit := GroundItems.find_unit(list, _ground_handoff.item, point, _ground_handoff.uid)
	if _ground_handoff.has("release"):
		world.sync_ground_items(list, focus)
		if is_instance_valid(world.ground_items): world.ground_items.fall_from(unit, _ground_handoff.release)
		return
	if _ground_handoff.action == "drop" and unit >= 0:
		list = list.duplicate()
		list.remove_at(unit)
		focus = -1 if unit == focus else (focus - 1 if unit < focus else focus)
	elif _ground_handoff.action == "pickup" and unit < 0:
		list = list.duplicate()
		var lifted := {"id": _ground_handoff.item, "world": session.world_id, "x": point.x, "y": point.y, "z": point.z}
		if not _ground_handoff.site.is_empty(): lifted["site"] = _ground_handoff.site
		list.append(lifted)
	world.sync_ground_items(list, focus)


func _pick_up_ground(index: int) -> void:
	if index >= 0 and index < items().ground.size():
		var entry: Dictionary = items().ground[index].duplicate()
		entry["index"] = index
		_pick_up_world(entry)


func _pick_up_world(entry: Dictionary) -> void:
	var bag := items()
	var id := bag.pick_up_loot(entry) if entry.has("site") else bag.pick_up(int(entry["index"]))
	if not id.is_empty():
		if InventoryModule.is_pack(id) and entry.has("phone_device") and bag.has("phone"):
			var device_state := phone().capture()
			device_state["device"] = entry["phone_device"]
			phone().restore(device_state)
		if not InventoryModule.is_pack(id):
			_play_hand_action("pickup", id, {"position": [entry.x, entry.y, entry.z], "site": entry.get("site", "")})
		audio.play("ui.pickup")
		if id in ["coil", "lens", "vial"] and facilities() != null:
			facilities().flags[id] = true     # carried again: the source does not hand out a second one
	for text: String in bag.take_notices():
		ui.show_notice(text)
	_ground_step(bag)
	_hint_cooldown = 0.0
	if ui.bag_open():
		_show_bag_contents()


func _set_hot(index: int, id: String) -> void:
	var bag := items()
	if bag == null or index < 0 or index >= BagPacking.HANDS: return
	var unit := ui.bag_selected_unit() if ui.bag_open() and ui.bag_selected() == id else 0
	if is_instance_valid(lan) and lan.playing():
		if id.is_empty():
			if bag.hot[index] == null: return
			var item := String(bag.hot[index])
			lan.send("hot", {"index": index, "item": item, "uid": _bag_unit_uid(item, bag.hot_unit(index)), "stow": true})
		else:
			lan.send("hot", {"index": index, "item": id, "uid": _bag_unit_uid(id, unit)})
		return
	if bag.set_hot(index, null if id.is_empty() else id, unit):
		var slot := "左手" if index == 0 else "右手"
		ui.show_notice("已放回书包。" if id.is_empty() else "「%s」放到%s" % [bag.item_name(id), slot])
		_show_bag_contents()
	else:
		ui.show_bag_notice("这里放不下该物品。")


# ---- locker hiding (patrol.js hideIn / hideOut) ----

func _hide_in(c: int, r: int) -> void:
	var watcher := patrol()
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	watcher.set_context(_patrol_context(room, pose))
	var spot := watcher.hide_in(c, r)
	for e: Dictionary in watcher.take_events():
		ui.show_notice(String(e["text"]))
	var s := CampusGeometry.to_scene(room, Vector2(spot["x"], spot["y"]))
	player.restore_pose({"position": [s.x, float(pose["position"][1]), s.y], "yaw": CampusGeometry.yaw_from_ang(float(spot["ang"])), "pitch": 0.0})
	player.hiding = true
	ui.show_hiding(true)


func _hide_out() -> void:
	var watcher := patrol()
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	watcher.set_context(_patrol_context(room, pose))
	var spot := watcher.hide_out()
	for e: Dictionary in watcher.take_events():
		ui.show_notice(String(e["text"]))
	if spot.has("x"):
		var s := CampusGeometry.to_scene(room, Vector2(spot["x"], spot["y"]))
		player.place({"position": [s.x, float(pose["position"][1]), s.y], "yaw": pose["yaw"], "pitch": pose["pitch"]})
	player.hiding = false
	ui.show_hiding(false)


## Item 7 of the 2026-11-14 horror plan (locker_overstay.gd): a locker kept too long while nothing hunts.
var locker_overstay := LockerOverstay.new()


func _locker_overstay_step(delta: float, watcher: PatrolModule, day_rules: SchoolModule) -> void:
	if watcher == null or (is_instance_valid(lan) and lan.active()):
		locker_overstay.reset()
		return
	var threat: bool = bool(watcher.pat["locked"]) or watcher.local_threat() or bool(watcher.pat["near"]) or watcher.local_chase()
	match locker_overstay.tick(delta, bool(watcher.hide["on"]), threat, wuda_kid().factor(0.10)):
		"knock":
			audio.play("dread.knock", {"k": 0.7, "pan": 0.2})
			ui.show_notice("我：……铁皮在响。不是外面，是柜子里面。")
		"breath":
			audio.play("threat.breath", {"k": 0.7})
			ui.show_notice("我：耳朵后面有呼吸声。这个柜子里不止我一个。")
		"push":
			day_rules.change_san(-LockerOverstay.SAN_COST, minf(day_rules.san, 1.0))
			_hide_out()
			ui.show_notice("我：有人对着我的后颈呼了一口气。我撞开柜门跌了出来——柜子里什么也没有。")


# ---- deaths (story.js kill / dreamWake) ----

func _handle_deaths() -> void:
	var day_rules := school()
	var fate := story()
	if day_rules == null or fate == null:
		return
	for req: Dictionary in day_rules.take_deaths():
		kill(String(req["msg"]), String(req["fx"]), String(req["source"]))
		if fate.over():
			return


func kill(msg: String, fx: String, source: String, retargeted: bool = false) -> void:
	var fate := story()
	if _death_phase == "dream_wake" or fate == null or fate.over():
		return
	if source == "assimilation" and school().tt >= 100.0:
		_reach_ending("false_normal")
		return
	if is_instance_valid(debug_flow) and debug_flow.god:
		ui.show_notice("【Dev】无敌挡下了死亡。")
		return
	var bag := items()
	var elixir := bag != null and bag.has("elixir")
	var immune := not elixir and not fate.dead and talent() != null and talent().prevent_death()
	var result := fate.kill(msg, fx, source, {"day": school().day if school() != null else 1, "has_elixir": elixir, "immune": immune, "retargeted": retargeted})
	if result.has("protected"):
		_show_protection(String(result.protected),source)
		if result["protected"] == "elixir":
			bag.remove("elixir")
		fact({"kind": "protect", "by": String(result["protected"])})
		if garage() != null:
			garage().rescued()
		school().survive(source)
		if patrol() != null:
			patrol().rescued()
		if anomaly() != null:
			anomaly().end_now()
		_apply_result(result)
		if source == "campus_fall" and _fall_back is Dictionary:
			var room_b: Variant = campus().room(session.world_id)
			var sb := CampusGeometry.to_scene(room_b, Vector2(float(_fall_back["x"]), float(_fall_back["y"])))
			player.restore_pose({"position": [sb.x, float(player.capture_pose()["position"][1]), sb.y], "yaw": CampusGeometry.yaw_from_ang(float(_fall_back["ang"]) + PI), "pitch": 0.0})
		_fall_back = null
		return
	if not result.get("dead", false):
		return
	_set_device_brightness(-1)
	if driving() or source == "car_chase" or source in CarChaseRules.DEATHS:
		audio.stop_owned("car_engine")
		audio.drive_pursuit(0.0, 0.0, 0.0)
		audio.stop_owned("car_radio")
	knife().cap.clear()
	ui.crack_glass()
	_clear_talent_view()
	if playtest.recording:
		playtest.horror.death(source)
	debug_flow.before_death()
	fact({"kind": "death", "source": source, "fx": fx, "wake": bool(result["wake"])})
	rules_dlc_flow.cancel()
	if not bool(result["wake"]):
		_score_death()
	if not result["wake"] and not (session.world_id in ["lift_dream", "portal_tunnel"]):
		var lp: Array = player.capture_pose()["position"]
		var lw := CampusGeometry.to_world(campus().room(session.world_id), float(lp[0]), float(lp[2]))
		_write_side("last_life.json", {"v": 1, "scene": session.world_id, "x": lw.x, "y": lw.y, "tsec": roundi(school().tsec), "day": school().day})
	_clear_plane()
	player.enabled = false
	player.clear_input()
	audio.stop("threat")
	if is_instance_valid(_lift_crowd_fx):
		_lift_crowd_fx.clear()
	var death_world := _campus_world()
	if death_world!=null and death_world.atmos_fx!=null:
		death_world.atmos_fx.clear()
	ui.hide_choice()
	ui.hide_bag()
	if bag != null: bag.cancel_search()
	if school() != null:
		school().cancel_inspection()
	if elevator() != null:
		elevator().cancel()
	ui.set_lift_close(false)
	ui.show_search(0.0)
	get_tree().paused = false
	_death_hold = float(result["hold"])
	_death_wait = 0.0
	_death_phase = "fade"
	var scene := DeathCG.resolve(source,fx)
	var record := _record_death()
	var variant := DeathSceneCatalog.variant_for(scene,int(record.get("sources",{}).get(source,0)))
	_death_hold = DeathSceneCatalog.SHORT_SECONDS if variant == "short" else DeathCG.duration(scene,_death_hold)
	_start_death_cg(scene,variant)
	if not fate.cause().is_empty():
		_record({"id": "failure:" + fate.death_source, "text": fate.cause(), "kind": "验证", "source": "刚才的经历"})
	if result["wake"]:
		if source == EntranceExam.CAUGHT_SOURCE and speedrun.run.is_empty():
			# Solo saves resume the player at the desk. Record the wake cost even
			# when the game is closed before the presentation completes.
			var checkpoint := session.capture(player.capture_pose())
			checkpoint["modules"]["story.death"]["data"]["wakes"] = fate.wakes + 1
			_write_save_checkpoint(checkpoint, true)
	elif speedrun.run.is_empty():
		saves.clear()
		ui.set_save_available(saves.exists())
	else:
		var rec_d := _read_speedrun()
		_speedrun_result(speedrun.fail("failed", rec_d), rec_d)


func _death_log_path() -> String:
	return saves.side_path("death_log.json")


func _record_death(id: String = "") -> Dictionary:
	var record := _read_death_log()
	if not id.is_empty() and (record.get("last", []) as Array).any(func(e: Dictionary) -> bool: return e.get("id") == id):
		return record
	var fate := story()
	archive_flow.record(fate.death_source, fate.death_fx)
	var updated := fate.log_death(record, school().day if school() != null else 1, session.world_id, id)
	_write_death_log(updated)
	return updated


func _read_death_log() -> Dictionary:
	var path := _death_log_path()
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary and SaveSchema.is_json_value(parsed) else {}


func _write_death_log(record: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(_death_log_path().get_base_dir())
	var file := FileAccess.open(_death_log_path(), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(record))
		file.close()


var _death_cg: DeathCG


## The cause's own scene (death_cg.gd), when it has one and there is a picture to draw on; else the fade effect only.
func _start_death_cg(fx: String, variant: String = "full") -> void:
	_stop_death_cg()
	var world := _campus_world()
	if not DeathCG.has(fx) or DisplayServer.get_name() == "headless":
		return
	_death_cg = DeathCG.new()
	_death_cg.name = "DeathCG"
	add_child(_death_cg)
	_death_cg.audio = audio
	_death_cg.options = settings
	_death_cg.character = session.character_id
	_death_cg.begin_live(fx, player, world, ui, DeathCG.duration(fx, StoryModule.duration(fx)), settings.get_int("reduce_flash") == 1,variant)
	if _death_phase == "fade":
		_death_cg.offer_skip(_finish_death)


func _stop_death_cg() -> void:
	if _death_cg != null and is_instance_valid(_death_cg):
		_death_cg.finish()
		_death_cg.queue_free()
	_death_cg = null


func _death_step(delta: float) -> void:
	if _death_phase != "fade":
		return
	_death_wait += delta
	if _death_cg != null and is_instance_valid(_death_cg) and _death_cg.on:
		_death_cg.tick(delta)
	else:
		ui.show_death_scene(story().death_fx, minf(1.0, _death_wait / maxf(0.2, _death_hold)))
	# story.js deathSkip: at least 0.6 s of the scene, then a key skips to the result.
	var skip := _death_wait >= 0.6 and (Input.is_action_just_pressed("interact") or Input.is_action_just_pressed("ui_accept"))
	if _death_wait >= _death_hold or skip:
		_finish_death()


func _show_protection(kind: String, source: String) -> void:
	_play_hand_action("cover")
	if DisplayServer.get_name() == "headless": return
	if is_instance_valid(_protection_cue): _protection_cue.queue_free()
	_protection_cue = SurvivalEffect.new()
	ui.get_node("Root").add_child(_protection_cue)
	var world := _campus_world()
	var face := SurvivalEffect.visible_face(world,source,player.camera)
	_protection_cue.begin(kind,face,player.camera,settings.get_int("reduce_flash") == 1,audio)


func _present_dream_wake(left: int, notice := "") -> void:
	if _death_phase == "dream_wake" or session == null or _dead(): return
	if lan.playing() and lan.network.room.phase != "playing": return
	_death_phase = "dream_wake"
	var run := session
	var previous_mouse := Input.mouse_mode
	var resume_waking := func() -> void:
		if session != run or _death_phase != "dream_wake": return
		_death_phase = ""
		_dream_wake = null
		if _pause_after_dream_wake:
			_pause_after_dream_wake = false
			pause_game()
		elif lan.playing():
			lan._sync_input()
		else:
			resume_game()
			Input.mouse_mode = previous_mouse
		ui.show_notice(notice if not notice.is_empty() else "……我猛地抬起头，后背全是汗。我还坐在自己的位子上。\n刚才那些——是梦吗？可我记得每一条走廊。\n" +
			("预知梦 · 还能再醒 %d 次" % left if left > 0 else "预知梦 · 下一次，不会再醒了"))
	if DisplayServer.get_name() == "headless":
		resume_waking.call()
		return
	_dream_wake = DreamWakeCut.new()
	add_child(_dream_wake)
	_dream_wake.finished.connect(resume_waking,CONNECT_ONE_SHOT)
	_dream_wake.finished.connect(_dream_wake.queue_free,CONNECT_ONE_SHOT)
	_dream_wake.begin(player,ui,audio,left,not lan.playing(),settings.get_int("reduce_flash") == 1,session.character_id)


func _finish_death() -> void:
	if _death_phase != "fade": return
	_stop_death_cg()
	var fate := story()
	if fate.wake_pending:
		var keep_exam_charge := fate.death_source == EntranceExam.CAUGHT_SOURCE
		var left := fate.finish_wake()
		fact({"kind": "wake"})
		if phone() != null:
			phone().dream(keep_exam_charge)
		ui.hide_terminal()
		if garage() != null:
			garage().cancel_chase()
		_leave_drive()
		_death_phase = ""
		school().dream_wake_reset()
		campus().close_all_doors()
		if patrol() != null:
			patrol().reset()
		if anomaly() != null:
			anomaly().dream_wake()
		player.hiding = false
		ui.show_hiding(false)
		if items() != null:
			items().snack_t = 0.0
		var seated := school().start_seated("teach1")
		travel("teach1", seated, false, true)
		player.seated = true
		player.enabled = false
		ui.hide_death()
		if keep_exam_charge: save_game(true)
		_present_dream_wake(left)
		return
	if _drive_view != null or fate.death_source == "car_chase" or fate.death_source in CarChaseRules.DEATHS:
		garage().cancel_chase()
		_leave_drive()
	_death_phase = "card"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.show_death_card(fate.death_msg, fate.epitaph(), fate.cause(), StoryModule.hints(_read_death_log()), achievements().run_new_labels() if achievements() != null else PackedStringArray(), _death_score_line(), fate.death_source, int(_read_death_log().get("sources",{}).get(fate.death_source,0)) == 1)


## Player state the patroller reads (old S / HIDE / Inspection state).
func _patrol_context(room: Variant, pose: Dictionary) -> Dictionary:
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var day_rules := school()
	var bag := items()
	var tsec := day_rules.tsec if day_rules != null else 700.0
	var cur: Dictionary = day_rules.inspection.get("current", {}) if day_rules != null else {}
	var height := float(p[1])
	if room != null and campus() != null and not campus().is_stairwell(session.world_id) and session.world_id not in ["bell1", "out"]:
		height = 0.0
	return {"scene": session.world_id, "x": w.x, "y": w.y, "fy": height, "seated": day_rules != null and day_rules.seated,
		"at_seat": day_rules != null and day_rules.at_my_seat(session.world_id, w), "excused": day_rules != null and day_rules.permit(),
		"on_leave": school() != null and school().on_leave(), "night": SchoolClock.is_night(tsec), "need_where": SchoolClock.need_where(tsec), "dead": story() != null and story().dead,
		"viol": day_rules.viol if day_rules != null else 0.0,
		"running": player.enabled and player.moving and player.sprinting,
		"playing": true, "inspection_room": String(cur.get("room", "")) if not cur.is_empty() else "",
		"calm": float(day_rules.inspection.get("calm", 0.0)) if day_rules != null else 0.0, "calm_room": String(day_rules.inspection.get("calm_room", "")) if day_rules != null else "",
		"has_seal": bag != null and bag.has("seal"), "exposed_pack": day_rules != null and day_rules.pack_exposed(),
		"handling_plane": paper() != null and paper().protects_from_patrol(),
		"active_seconds": day_rules.active_seconds if day_rules != null else 0.0, "car_chase": false}


## The phone camera photographs the actual viewport, so it shares this camera and its occluders.
## The separate road and rear-view stage suspend the solo school simulation while driving.
func _patrol_unobserved(point: Dictionary, landing: bool = false, listening: bool = false) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam != player.camera: return false
	var source := String(point["scene"])
	var frame := Transform3D.IDENTITY
	if router.same_space(source, session.world_id):
		frame = router.resident.global_transform * router.resident.space.frame(source)
	elif source == session.world_id and _campus_world() != null:
		frame = _campus_world().global_transform
	else:
		# Detached regions cannot certify the presence of physical walls in this viewport.
		return false
	var feet := PatrolObservation.point_in_space(point, frame)
	if landing and not PatrolObservation.can_stand(feet, cam.get_world_3d()): return false
	var eye := PatrolObservation.view(cam.global_transform, PatrolObservation.half_angles(cam), patrol().nightmare.horizontal_margin)
	var blocked := PatrolObservation.blocked_by_structure.bind(cam.get_world_3d())
	return PatrolObservation.visually_hidden(feet, eye, blocked) if listening else PatrolObservation.hidden(feet, [eye], blocked)


func _nightmare_context(context: Dictionary) -> Dictionary:
	context["diff"] = story().diff
	if story().diff != "hard": return context
	context["run_seed"] = phone().run_seed
	context["unobserved"] = _patrol_unobserved
	context["safe_landing"] = _patrol_unobserved.bind(true)
	context["nightmare_paused"] = ui.choice_open() or ui.loading() or opening_busy() or knife_flow.captured() or _paper_owns_input() \
		or body().fall != null or _death_phase != "" or get_viewport().get_camera_3d() != player.camera
	return context


func _play_patrol_cue(e: Dictionary) -> void:
	var p: Dictionary = e["point"]
	var source := String(p["scene"])
	if source != session.world_id and not router.same_space(source, session.world_id): return
	var frame := Transform3D.IDENTITY
	if source != session.world_id:
		var space := router.resident.space
		frame = space.frame(session.world_id).affine_inverse() * space.frame(source)
	var pos := PatrolObservation.point_in_space(p, frame) + Vector3.UP
	var cue := String(e["cue"])
	if not PatrolPrecursor.transfer_cue(cue).is_empty():
		var view := player.scene_camera_transform()
		var direction := pos - view.origin
		_patrol_cue_sound(cue, {"pan": view.basis.x.dot(direction.normalized())}, maxf(.25, 1.0 - direction.length() / 80.0))
		return
	var reaching := player.scene_camera_transform().origin.distance_to(pos) <= (80.0 if cue == "teleport" else 30.0)
	if reaching: _patrol_cue_sound(cue, {"pos": pos})


func _patrol_cue_sound(cue: String, options: Dictionary, gain: float = 1.0) -> void:
	var transfer := PatrolPrecursor.transfer_cue(cue)
	if not transfer.is_empty():
		options.merge({"k": gain * .55, "lp": .42}, true)
		audio.play(transfer["sound"], options)
		ui.show_sound_caption(transfer["caption"])
		return
	var ids := {"haste": "dread.chair", "memory": "foley.door", "intercept": "dread.door", "breath": "threat.breath", "teleport": "foley.door"}
	if not ids.has(cue): return
	options["k"] = gain * (0.28 if cue == "breath" else 0.48)
	options["lp"] = 0.6
	audio.play(String(ids[cue]), options)
	if cue == "memory":
		var drawer := options.duplicate()
		drawer["k"] = gain * 0.27
		drawer["at"] = 0.25
		audio.play("dread.desk", drawer)
	if cue == "teleport" and settings.get_int("sub") > 0:
		if ui.has_method("show_sound_caption"):
			ui.call("show_sound_caption", "［远处的门关上了］")
		else:
			ui.show_notice("［远处的门关上了］")


func _report_sanity() -> void:
	var watcher := patrol()
	if watcher == null or story().over(): return
	var room: Variant = campus().room(session.world_id)
	var feet := CampusGeometry.to_world(room, player.position.x, player.position.z)
	watcher.use_sense(watcher.sanity_report(session.world_id, feet, school().active_seconds))


func _patrol_step(delta: float, watcher: PatrolModule, day_rules: SchoolModule, room: Variant, pose: Dictionary) -> void:
	if watcher == null:
		return
	for e: Dictionary in day_rules.take_events():
		if e["kind"] == "absence":
			watcher.registered_absence(String(e["id"]))
			fact({"kind": "patrol", "what": "permanent"})
		elif e["kind"] == "exam":
			fact({"kind": "exam", "phase": e["phase"], "pass": e.get("pass", false), "day": e.get("day", 1)})
		elif e["kind"] == "inspection":
			fact(e)
		elif e["kind"] == "rollcall_sound":
			audio.play(e["cue"], {"k": .65})
	watcher.set_context(_nightmare_context(_patrol_context(room, pose)))
	watcher.use_sense(watcher.sprint_report())
	watcher.tick(delta)
	for e: Dictionary in watcher.take_events():
		match e["kind"]:
			"patrol_cue":
				_play_patrol_cue(e)
			"violation":
				day_rules.add_violation(float(e["amount"]))
			"remove_item":
				if items() != null:
					items().remove(String(e["id"]))
			"notice":
				ui.show_notice(String(e["text"]))
			"toast":
				ui.show_notice(String(e["text"]))
			"kill":
				var retargeted := bool(e.get("retargeted", false))
				if e["source"] == "patrol" and wuda_kid().withstand_capture():
					day_rules.change_san(-10.0, 1.0)
					watcher.rescued()
					ui.show_notice("巡查者松开了手。")
					save_game(true)
					return
				if e["source"]!="patrol" or e["fx"]!="grip" or not knife_flow.catch_player(String(e["msg"]), retargeted):
					kill(String(e["msg"]), String(e["fx"]), String(e["source"]), retargeted)
				return


## Facts for the achievements: transitions of the run, never the rules themselves.
func _progress_step(watcher: PatrolModule, day_rules: SchoolModule, weird: AnomalyModule) -> void:
	if achievements() == null or story().over():
		return
	if day_rules.day != _seen_day:
		_seen_day = day_rules.day
		fact({"kind": "day", "day": _seen_day})
	if not achievements().rooms.has(session.world_id):
		fact({"kind": "room", "id": session.world_id})
	if weird != null:
		var id := weird.active_id()
		if id != _ach_started:
			if id != "":
				fact({"kind": "anomaly", "phase": "start", "id": id, "public": id != "cola"})
				if id != "cola": remember("anomaly:campus", String(AnomalyModule.DEFS[id]["msg"]), _location_name(), day_rules.day)
			elif _ach_started != "":
				fact({"kind": "anomaly", "phase": "end", "id": _ach_started, "survived": not story().dead, "lethal": bool(AnomalyModule.DEFS[_ach_started].get("lethal", false))})
			_ach_started = id
	if watcher != null:
		var locked := bool(watcher.pat["locked"])
		var hid := bool(watcher.hide["on"])
		if _seen_lock_ach and not locked and not hid and not story().dead:
			fact({"kind": "patrol", "what": "lost"})
		if _seen_hide and not hid and _seen_lock_ach and not story().dead:
			fact({"kind": "patrol", "what": "locker"})
		if locked and not _seen_lock_ach and not story().dead:
			fact({"kind": "patrol", "what": "locked", "permanent": bool(watcher.pat["permanent"])})
		_seen_lock_ach = locked
		_seen_hide = hid


## The patroller heard before it is seen, in three tiers (patrol_precursor.gd, 2026-11-14 horror plan item 2).
var patrol_precursor := PatrolPrecursor.new()
var _precursor_blinks := 0
var _await_blink_sound := false


func _patrol_precursor_step(delta: float, watcher: PatrolModule) -> void:
	var d := dread()
	if watcher == null or d == null or story().dead or get_tree().paused:
		patrol_precursor.step(delta, INF, false)
		ui.glass.state.patrol(0,false)
		return
	var blinks := int(watcher.pat["nightmare"]["blinks"])
	if blinks != _precursor_blinks:
		patrol_precursor.step(0.0, INF, false)
		_await_blink_sound = blinks > _precursor_blinks
		_precursor_blinks = blinks
	var metric := watcher.approach()
	var heard: bool = not metric.is_empty() and watcher.pat["state"] == "walk" and not watcher.figure_visible()
	if _await_blink_sound and not metric.is_empty() and not heard and watcher.pat["state"] == "walk":
		heard = _patrol_unobserved(watcher.position(), false, true)
		if not heard: _await_blink_sound = false
	var metres := float(metric["distance"]) * CampusGeometry.U2M if not metric.is_empty() else INF
	var cue := patrol_precursor.step(delta, metres, heard)
	ui.glass.state.patrol(patrol_precursor.tier,watcher.local_chase())
	if cue.is_empty() or (cue["id"] == "dread.steps" and watcher.nightmare_ability() == "quiet" and metres > PatrolPrecursor.FAR_M * 0.5):
		return
	_await_blink_sound = false
	d.set_context(_dread_context())
	var dir: Variant = metric.get("direction")
	var w := Vector2(float(dir["x"]), float(dir["y"])) if dir is Dictionary else Vector2(float(d._c.get("x", 0.0)), float(d._c.get("y", 0.0)))
	var pl := d.place(w)
	audio.play(String(cue["id"]), {"pan": float(pl["pan"]), "k": float(cue["k"]), "lp": (0.35 if bool(pl["muffled"]) else 1.0) * (0.7 if bool(pl["behind"]) else 1.0)})


## Sound layers and cues from the current state (AudioFx never changes a rule).
func _audio_step(delta: float, watcher: PatrolModule, day_rules: SchoolModule, room: Variant, p: Array) -> void:
	if audio == null or story().over():
		return
	var weird := anomaly()
	var an_id := weird.active_id() if weird != null else ""
	ui.glass.state.weather(session.world_id=="out" and an_id in ["rain","raindots"],weird!=null and weird.under_roof(),day_rules.day)
	var near := 0.0
	var patrol_pos: Variant = null
	if watcher != null and watcher.figure_visible():
		var dist := watcher.distance()
		near = clampf(1.0 - dist / 360.0, 0.0, 1.0)
		var fs := CampusGeometry.to_scene(room, Vector2(float(watcher.pat["x"]), float(watcher.pat["y"])))
		patrol_pos = Vector3(fs.x, float(watcher.pat["fy"]) + 0.2, fs.y)
	if is_instance_valid(lan) and lan.playing():
		var visible := lan.visible_patrol()
		patrol_pos = visible["position"] + Vector3.UP * 0.2 if not visible.is_empty() else null
	var scene := session.world_id
	var w_here := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var out_room := CampusData.layout("out")
	var cw := _campus_world()
	var night := 0.0
	if cw != null and cw.lighting != null:
		night = 1.0 - float(cw.lighting.sun_at(day_rules.tsec / 60.0)["day"])
	ui.glass.environment_light(1.0-night,scene=="out")
	var behind := false
	if patrol_pos is Vector3:
		var to_p: Vector3 = (patrol_pos as Vector3) - player.scene_camera_transform().origin
		behind = (-player.scene_camera_transform().basis.z).dot(to_p.normalized()) < -0.2
	var big := false
	if room is Dictionary and (room as Dictionary).has("cols"):
		big = int(room["cols"]) * int(room["rows"]) > 900
	audio.update(delta, {"scene": scene, "out": scene == "out", "night": night, "dead": story().dead,
		"surface": AudioFx.surface(scene, scene == "bell1" and float(p[1]) > 0.4, w_here, out_room.get("objects", []), float(out_room.get("SC", 1.0))),
		"san": day_rules.san, "viol": day_rules.viol, "anomaly": an_id, "shelter": weird != null and weird.under_roof(), "brolly": items() != null and items().brolly_up, "moving": player.moving, "running": player.sprinting,
		"hiding": player.hiding, "body": float(_sense_view.get("breath", 0.0)), "bpm": float(_sense_view.get("bpm", 0.0)),
		"horror_audio": float(settings.get_int("horror_audio")) / 100.0,
		"chase": watcher != null and watcher.chasing(), "threat": watcher != null and watcher.local_threat(),
		"patrol_pos": patrol_pos, "patrol_behind": behind, "patrol_ability": watcher.nightmare_ability() if watcher != null else "", "big": big, "blackout": weird != null and weird.blackout_now(),
		"moth_near": cw.anomaly_fx.moth_nearness() if cw != null and cw.anomaly_fx != null and an_id in ["moth", "rain"] else 0.0,
		"echo": dread() != null and dread().echo})
	_patrol_precursor_step(delta, watcher)
	# fx/weather.js: in the rain a bolt every 6–14 s, the screen whitens twice and the thunder comes late.
	if an_id in ["rain", "raindots"]:
		_bolt_next -= delta
		if _bolt_next <= 0.0:
			_bolt_next = 6.0 + randf() * 8.0
			var near_b := randf()
			ui.flash_light(0.45 + 0.3 * (1.0 - near_b))
			get_tree().create_timer(0.09 + randf() * 0.08).timeout.connect(func() -> void: ui.flash_light(0.35))
			audio.thunder(0.4 + near_b * 2.0, 1.0 - near_b * 0.6, scene != "out")
	else:
		_bolt_next = 6.0
	if cw != null and cw.lighting != null:
		cw.lighting.crackle_from = player.camera
		for c: Dictionary in cw.lighting.crackles:
			if float(c["k"]) >= 0.05:
				audio.play("world.crackle", {"k": float(c["k"]), "pan": float(c["pan"])})
		cw.lighting.crackles.clear()
	# tickSchoolBell: the bell when the period changes (outdoors quieter and muffled).
	var period := String(SchoolClock.period_at(day_rules.tsec)[2])
	if _audio_period != "" and period != _audio_period and not story().dead and session.world_id != "lift_dream":
		var bell_kind := "start" if SchoolClock.period_at(day_rules.tsec)[3] == "教室" else "end"
		audio.school_bell(bell_kind, session.world_id == "out", atmos().bell_tune(bell_kind, day_rules.tsec) if atmos() != null else {})
	_audio_period = period
	if watcher != null:
		var locked := bool(watcher.pat["locked"])
		if locked and not _seen_lock:
			audio.play("threat.sting")
		_seen_lock = locked
	if an_id != _seen_anomaly:
		if an_id != "":
			audio.anomaly_start(an_id)
		elif _seen_anomaly != "":
			audio.play("anomaly.end")
		_seen_anomaly = an_id
		_seen_phase = 0
	if weird != null and an_id in ["cup", "cola"]:
		# cupFall / colaFall while it drops, cupHit / colaHit on landing (audio.js).
		var phase := int((weird.an["data"] as Dictionary).get("phase", 0))
		if phase != _seen_phase:
			if phase == 1:
				audio.play("foley.%sFall" % an_id)
			elif phase == 2:
				audio.play("foley.%sHit" % an_id)
		_seen_phase = phase


# ---- facilities, rest and the portal (game/features/campus/facilities_module.gd) ----

func _facility_context() -> Dictionary:
	var ctx := _facility_context_base()
	var kid := wuda_kid()
	ctx["action_cooldown_mul"] = kid.action_cooldown_mul()
	ctx["operation_duration_mul"] = kid.factor(-0.15)
	ctx["rollcall_claim"] = school().seat_card.outstanding()
	ctx["hotwire"] = talent() != null and talent().has("drive")
	var cars := garage()
	ctx["car_row"] = int(cars.car_right.split(":")[1]) + 1 if cars != null and not cars.car_right.is_empty() else 1
	return ctx


func _facility_context_base() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var day_rules := school()
	var bag := items()
	var weird := anomaly()
	var meal := false
	for m: Array in CampusData.campus().get("meals", []):
		if day_rules.tsec >= float(m[0]) and day_rules.tsec < float(m[1]):
			meal = true
	return {"cooperative": is_instance_valid(lan) and lan.playing(), "scene": session.world_id, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])), "tsec": day_rules.tsec,"day":day_rules.day,
		"clock": day_rules.game_clock(), "meal": meal, "rest_mul": float(day_rules.pressure()["rest"]), "exam": day_rules.exam,
		"has": func(id: String) -> bool: return bag != null and bag.has(id),
		"add": func(id: String) -> bool: return _add_item(id),
		"remove": func(id: String) -> void:
			if bag != null:
				bag.remove(id),
		"anomaly": weird.pendulum_info() if weird != null else {},
		"busy": (weird != null and weird.is_active()) or day_rules.inspection_pending() or (patrol() != null and patrol().local_chase()),
		"gate_n_map": CampusData.campus()["gates"]["n"], "bound_x1": float(CampusData.campus()["bound_map"]["x1"]),
		"closed": DayModule.CLOSED if days() != null and days().today(day_rules.day, day_rules.tsec) == "occupied" else [], "drain_mul": _drain_mul()}


## Inventory add with the old messages (a full bag says so).
func _add_item(id: String) -> bool:
	var bag := items()
	if bag == null:
		return false
	var ok := bag.add(id)
	if ok:
		audio.play("ui.pickup")
	for text: String in bag.take_notices():
		ui.show_notice(text)
	return ok


func _facility_step() -> void:
	var fac := facilities()
	if fac == null:
		return
	fac.set_context(_facility_context())
	fac.spot_tick()
	var world := _campus_world()
	if world != null:
		world.show_portal(bool(fac.portal["open"]), bool(fac.portal["sketch"]))


func _apply_facility_events() -> void:
	var fac := facilities()
	if fac == null:
		return
	for e: Dictionary in fac.take_events():
		match e["kind"]:
			"clue":
				if runscore() != null:
					runscore().add_clue(String(e["id"]), school().day)
			"record":
				_record(e)
			"notice", "toast":
				ui.show_notice(String(e["text"]))
			"san":
				school().change_san(float(e["amount"]), float(e.get("min", -INF)), float(e.get("max", INF)))
			"rest_gain":
				school().change_san(snappedf(float(e["base"]) * float(school().pressure()["rest"]), 0.1), -INF, 100.0)
			"sleep_overnight":
				school().advance_game_time(SchoolClock.DAY_END - school().tsec, SchoolClock.WAKE_TIME)
				fac.set_context(_facility_context())
				fac.finish_overnight()
				_apply_facility_events()
				save_game(true)
			"advance":
				school().advance_game_time(float(e["minutes"]))
			"stamina":
				school().change_stamina(float(e["amount"]))
			"skip":
				ui.show_notice("…%d 分钟过去了 · %s" % [int(e["minutes"]), e["name"]])
			"fact":
				fact({"kind": "rest", "key": String(e["key"])})
				if String(e["key"]) == "pc":
					_start_snake()
			"anomaly_lock":
				if anomaly() != null:
					anomaly().lock_forecast()
			"anomaly_end":
				if anomaly() != null:
					anomaly().end_now()
			"exam_start":
				if school().exam_start():
					ui.show_notice("考试模式 · 今天剩下的课都是考试，熄灯后结束")
			"bell":
				audio.play("event.bigBell", {"k": e.get("strength", 1.0)})
			"save":
				save_game(true)
			"map":
				_play_hand_action("map", "map")
				ui.show_list("地图 · 记下的地方", fac.spot_rows().map(func(r: Dictionary) -> Dictionary: return {"text": r["name"] if r["on"] else "？？？", "on": r["on"], "memo": ""}))
			"travel":
				_facility_travel(e)
				return
			"route_hint":
				_route_hint(String(e["route"]))
			"kill":
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				return
			"later":
				var run := session
				get_tree().create_timer(float(e["seconds"]), false).timeout.connect(func() -> void:
					if session == run and facilities() != null and not story().over() and not ui.choice_open():
						facilities().set_context(_facility_context())
						facilities().portal_ask()
						_apply_facility_events())
			"choice":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var f := facilities()
					if f != null and mine == _choice_count:
						f.set_context(_facility_context())
						f.choose(index)
						_apply_facility_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"])
			"ending":
				_reach_ending(String(e["id"]))
				return
	for text: String in school().take_notices():
		ui.show_notice(text)


func _facility_travel(e: Dictionary) -> void:
	var world := String(e["world"])
	var pose: Dictionary
	if e.has("x"):
		var s := CampusGeometry.to_scene(campus().room(world), Vector2(float(e["x"]), float(e["y"])))
		pose = {"position": [s.x, 0.05, s.y], "yaw": CampusGeometry.yaw_from_ang(float(e["ang"])), "pitch": 0.0}
	else:
		pose = campus().default_spawn(world)
	travel(world, pose, false, true)


# ---- the low-SAN picture (game/features/school/sensory_rules.gd) ----

var _sense_body := -1.0
var _sense_view: Dictionary = {}
var _sense_t := 0.0
var _blink_plan: Array = []
var _blink_t := 0.0
var _blink_next := 0.0
var _sense_rng := RandomNumberGenerator.new()
var _ghost_t := 9.0
var _ghost_dur := 1.0
var _ghost_next := 8.0
var _ghost_a := 0.0
var _ghost_spin := 0.0


func _reset_sensory() -> void:
	_set_device_brightness(-1)
	ui.reset_post()
	_sense_body = -1.0
	_sense_t = 0.0
	_sense_view = {}
	_blink_plan = []
	_blink_t = 0.0
	_blink_next = 0.0
	_ghost_t = 9.0
	_ghost_next = 0.0
	_ghost_a = 0.0
	_ghost_spin = 0.0


func _sensory_step(delta: float) -> void:
	_sense_t += delta
	_sense_body = SensoryRules.step(_sense_body, school().san, delta)
	var watcher := patrol()
	var v := SensoryRules.view(_sense_body, {"time": _sense_t, "distortion": settings.get_int("distortion"), "reduce_flash": settings.get_int("reduce_flash") == 1, "threat": watcher != null and watcher.local_threat(),
		"takeover": driving() or ui.terminal_open() or exam_flow.course_visible() or ui._cut_active,
		"visual": float(settings.get_int("horror_visual")) / 100.0, "hallucination": float(settings.get_int("hallucination")) / 100.0,
		"chase": watcher != null and watcher.chasing()})
	_sense_view = v
	# The picture follows the body's sounds (modules/sensory): the view tightens as the heart beats and
	# presses in as the breath is taken, from the moment the sound starts (muted or not).
	v["pulse_env"] = float(v["pulse"]) * exp(-audio.pulse_t / 0.18)
	var it := audio.inhale_t
	v["inhale"] = sin(PI / 2.0 * it / 0.55) if it < 0.55 else (cos(PI / 2.0 * (it - 0.55) / 1.05) if it < 1.6 else 0.0)
	# Ghosting: now and then a faint offset copy drifts for 0.8–1.6 s; the lower the SAN, the oftener.
	_ghost_t += delta
	if float(v["ghost"]) > 0.0:
		_ghost_next -= delta
		if _ghost_next <= 0.0 and _ghost_t >= _ghost_dur:
			_ghost_t = 0.0
			_ghost_dur = 0.8 + 0.8 * _sense_rng.randf()
			_ghost_a = _sense_rng.randf() * TAU
			_ghost_spin = (_sense_rng.randf() - 0.5) * 1.6
			_ghost_next = (11.0 - 7.0 * minf(1.0, (_sense_body - 0.45) / 0.45)) * (0.75 + 0.5 * _sense_rng.randf())
	else:
		_ghost_next = maxf(_ghost_next, 2.0)
	v["ghost_env"] = float(v["ghost"]) * sin(PI * _ghost_t / _ghost_dur) if _ghost_t < _ghost_dur else 0.0
	var ga := _ghost_a + _ghost_spin * minf(_ghost_t, _ghost_dur)
	v["ghost_dir"] = [cos(ga), sin(ga)]
	var blink := 0.0
	if float(v["flicker"]) > 0.0:
		if _blink_plan.is_empty():
			_blink_next -= delta
			if _blink_next <= 0.0:
				_blink_plan = SensoryRules.blink_plan(_sense_body, _sense_rng)
				_blink_t = 0.0
		else:
			_blink_t += delta
			blink = SensoryRules.blink_at(_blink_plan, _blink_t) * float(v["flicker"])
			if _blink_t >= SensoryRules.blink_end(_blink_plan):
				_blink_plan = []
				_blink_next = float(v["flicker_gap"]) * (0.7 + 0.6 * _sense_rng.randf())
	else:
		_blink_plan = []
	ui.show_sensory(v, blink, _sense_t)
	var post := ui.scene_post()
	var fnm := fake_normal()
	post.step(delta,fnm != null and fnm.active(),school().san)
	var exposure := 1.0
	if settings.get_int("auto_brightness") == 1 and _sense_body >= 0.17 and not driving() and not story().over() and not ui._cut_active:
		var adjusted := mini(settings.get_int("brightness_cap"), roundi(80.0 - _sense_body * 20.0))
		if not _set_device_brightness(adjusted): exposure -= _sense_body * 0.15
	else:
		_set_device_brightness(-1)
	post.parameter("brightness",float(settings.get_int("bright")) / 100.0 * exposure)
	post.parameter("red",watcher.red if watcher != null else 0.0)
	var a: Dictionary = anomaly().an if anomaly() != null else {}
	var gaze_target := 0.0
	if a.get("active",false) and a.get("id")=="stare":
		gaze_target=.35+.45*clampf(float(a.get("acc",0.0))/1.8,0,1)+(.2 if a.get("data",{}).get("hit",false) else 0.0)
	post.gaze_level += (gaze_target-post.gaze_level)*minf(1.0,delta*2.4)
	post.parameter("gaze",post.gaze_level)
	post.quality = settings.get_int("lighting_detail")


var _window_brightness := -1


func _set_device_brightness(percent: int) -> bool:
	if not Engine.has_singleton("WdfzEntryDiagnostics"): return false
	var native := Engine.get_singleton("WdfzEntryDiagnostics")
	if not native.has_method("setWindowBrightness"): return false
	if percent != _window_brightness:
		_window_brightness = percent
		native.call("setWindowBrightness", percent)
	return true


# ---- atmosphere (game/features/story/dread_module.gd) ----

func _dread_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var weird := anomaly()
	var watcher := patrol()
	var day_rules := school()
	var cw := _campus_world()
	var night := 0.0
	if cw != null and cw.lighting != null:
		night = 1.0 - float(cw.lighting.sun_at(day_rules.tsec / 60.0)["day"])
	var busy := story().dead or get_tree().paused or ui.choice_open() or ui.terminal_open() or driving() or phone_open() or snake_open() \
		or (weird != null and bool(weird.an["active"])) or (watcher != null and watcher.local_chase()) or day_rules.inspection_active() \
		or (days() != null and days().waiting != null) or session.world_id in ElevatorModule.RIDE_ROOMS or session.world_id == "portal_tunnel" \
		or (fake_normal() != null and fake_normal().active())
	var rid := session.world_id
	return {"scene": rid, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])), "san": day_rules.san, "viol": day_rules.viol,
		"night": night, "day": day_rules.day, "busy": busy, "an_active": weird != null and bool(weird.an["active"]),
		"an_next": float(weird.an["next"]) if weird != null else -1.0, "an_next0": int(weird.an["next0"]) if weird != null else 0,
		"chase": watcher != null and watcher.local_chase(), "inspect": day_rules.inspection_active(),
		"tsec": day_rules.tsec, "free": String(SchoolClock.period_at(day_rules.tsec)[3]) == "自由",
		"door_open": func(c: int, r: int) -> bool: return campus().is_open(CampusGeometry.door_key(campus().room(rid), c, r))}


func _dread_step(delta: float) -> void:
	var d := dread()
	if d == null:
		return
	var ctx := _dread_context()
	d.set_context(ctx)
	d.tick(delta)
	_apply_dread_events()
	ctx["surface"] = _atmos_surface()
	ctx["blocked"] = _atmos_blocked()
	ctx["safe"] = _atmos_safe()
	ctx["diff"] = story().diff
	var watcher := patrol()
	ctx["watcher_at"] = func() -> Variant: return AtmosDirector.watcher_position(watcher, session.world_id, router.resident.space if is_instance_valid(router.resident) else null)
	atmosphere_view.show_event(self, d.director.tick(delta, d, ctx))
	_read_wall_notice()


func _atmos_surface() -> int:
	if _atmos_join_grace > 0.0: return AtmosDirector.BLOCKED
	if ui._mode != "play" or ui.loading() or ui.choice_open() or ui.terminal_open() or snake_open(): return AtmosDirector.BLOCKED
	if is_instance_valid(ui.map_panel) and ui.map_panel.visible:
		return AtmosDirector.MAP if ui.map_view.player_pixel().is_finite() else AtmosDirector.BLOCKED
	if phone_open(): return AtmosDirector.PHONE
	if not player.enabled or ui.notes_open() or ui.bag_open(): return AtmosDirector.BLOCKED
	return AtmosDirector.WORLD


func _atmos_blocked() -> bool:
	if session == null or not session.running or story().over() or opening_busy() or get_tree().paused: return true
	if session.world_id in CampusSpace.SEPARATE or session.world_id in ElevatorModule.RIDE_ROOMS: return true
	if is_instance_valid(_ending_cut) and _ending_cut.on: return true
	# Optional survival presentations also take priority over a personal cue.
	var waking: Variant = get("_dream_wake")
	if (is_instance_valid(waking) and waking.on) or is_instance_valid(get("_protection_cue")): return true
	if not _death_phase.is_empty() or knife_flow.captured() or _paper_owns_input() or driving() or player.hiding: return true
	if lan.playing() and (lan.spectating() or lan._paused or lan._lost or lan.network.room.phase != "playing" or bool(lan.current.get("vehicle", false))): return true
	return patrol().chasing() or anomaly().is_active() or school().inspection_active() or days().waiting != null or fake_normal().active()


func _atmos_safe() -> bool:
	# The starting desk and dormitory are the places to rest and resume an investigation.
	var room: Variant = campus().room(session.world_id)
	return school().in_dorm(session.world_id) or school().at_my_seat(session.world_id, CampusGeometry.to_world(room, player.position.x, player.position.z))


func _atmos_permits(cue: Dictionary) -> bool:
	if _atmos_blocked() or (cue.id in AtmosDirector.STRONG and _atmos_safe()): return false
	var surface := _atmos_surface()
	if cue.id == "F4": return surface == AtmosDirector.PHONE and AtmosDirector.clock_safe(school().tsec)
	if cue.id == "F5": return surface == AtmosDirector.MAP
	return surface == AtmosDirector.WORLD


## A wall point from the dread module (a wall or door tile centre, world units) as the face towards the
## player in scene metres, at reading height, and the yaw that turns the text to the reader.
func _wall_face(w: Vector2) -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var tile := CampusGeometry.to_scene(room, w)
	var p: Array = player.capture_pose()["position"]
	var me := Vector2(float(p[0]), float(p[2]))
	var dir := (me - tile).normalized() if me.distance_to(tile) > 0.01 else Vector2(0.0, 1.0)
	var half := float(room["tw"]) * CampusGeometry.U2M * 0.5 if room is Dictionary and room.has("tw") else 0.5
	# Lay the text flat on the wall: the axis-aligned side of the tile that is open and faces the player.
	if room is Dictionary and room.has("grid"):
		var best := -2.0
		var axis := dir
		for n: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			var step := Vector2(float(room["tw"]), float(room["th"])) * n
			if CampusGeometry.tile_at(room, w + step) == "#" or n.dot(dir) <= best:
				continue
			best = n.dot(dir)
			axis = n
			half = absf(step.x + step.y) * CampusGeometry.U2M * 0.5
		dir = axis
	var face := tile + dir * (half + 0.02)
	return {"pos": Vector3(face.x, float(p[1]) + 1.45, face.y), "yaw": atan2(dir.x, dir.y)}


## The corridor notice is written into the notebook once it has actually been read: within 2.5 m, facing it.
func _read_wall_notice() -> void:
	var cw := _campus_world()
	var d := dread()
	if cw == null or d == null or d.notice.is_empty() or cw.wall_text_kind() != "notice" or investigation() == null:
		return
	var id := "notice:%d" % int(d.notice["day"])
	if investigation().entries.has(id):
		return
	var at: Variant = cw.wall_text_position()
	if not (at is Vector3):
		return
	var to: Vector3 = (at as Vector3) - player.scene_camera_transform().origin
	if to.length() > 2.5 or (-player.scene_camera_transform().basis.z).dot(to.normalized()) < 0.75:
		return
	var parts: PackedStringArray = []
	for i in (d.notice["lines"] as Array).size():
		var l: Dictionary = d.notice["lines"][i]
		parts.append(String(l["text"]) + ("（红字，没有盖章）" if bool(l["fake"]) else ""))
	investigation().record(id, "第%d天走廊里的教务处通知：%s" % [int(d.notice["day"]), " / ".join(parts)], "规则", "走廊通知")


func _apply_dread_events() -> void:
	var d := dread()
	if d == null:
		return
	var cw := _campus_world()
	for e: Dictionary in d.take_events():
		match e["kind"]:
			"dread":
				var pl: Dictionary = e["place"]
				audio.play("dread." + String(e["cue"]), {"pan": float(pl["pan"]), "k": float(pl["k"]),
					"lp": (0.35 if bool(pl["muffled"]) else 1.0) * (0.7 if bool(pl["behind"]) else 1.0), "place": pl})
			"duck":
				audio.duck(float(e["sec"]))
			"precursor":
				audio.play("threat.precursor", {"k": clampf(float(e["k"]), 0.2, 1.0)})
			"visit":
				if cw != null:
					if e["fx"] == "lamp" and cw.lighting != null:
						cw.lighting.dread_lamp = int(e["i"])
					elif e["fx"] == "note":
						cw.show_dread_note(String(e["text"]), float(e["seed"]), player.capture_pose())
					elif e["fx"] == "board":
						var face := _wall_face(Vector2(float(e["x"]), float(e["y"])))
						cw.show_wall_text("board", [String(e["text"])], face["pos"], float(face["yaw"]))
			"notice":
				if cw != null:
					var face := _wall_face(Vector2(float(e["x"]), float(e["y"])))
					cw.show_wall_text("notice", e["lines"], face["pos"], float(face["yaw"]))
			"clear":
				if cw != null:
					cw.show_dread_note("", 0.0, {})
					cw.show_wall_text("", [], Vector3.ZERO, 0.0)
					if cw.lighting != null:
						cw.lighting.dread_lamp = -1


# ---- settings (game/infrastructure/settings/game_settings.gd) ----

func _setting_changed(key: String, value: int) -> void:
	if key == "clear_last_life":
		_write_side("last_life.json", null)
		if marks() != null:
			marks().last_life = null
		_marks_key = ""
		ui.show_notice("已清除上一局的痕迹")
		return
	if key == "reset_comfort":
		settings.reset_comfort()
		ui.show_notice("操作与文字设置已恢复默认")
	else:
		settings.set_value(key, value)
		if key == "quality":
			ui.show_notice("画质：" + String(GameSettings.QUALITY_LABELS[settings.get_int("quality")]))
	var saved := settings.save_file()
	if key in GraphicsProfile.FRAME_KEYS:
		RenderQuality.apply_frame_limit(settings.get_int("fps_limit"),settings.get_int("vsync")==1)
	else: _apply_settings()
	ui.settings_saved(settings.values, saved)


func _binding_changed(action: String, slot: int, key: int) -> void:
	var r := KeyBindings.assign(settings.bindings, action, slot, key)
	if not bool(r["ok"]):
		ui.bindings_saved(settings.bindings, String(r["why"]))
		return
	var note := "「%s」：%s" % [KeyBindings.label(action), KeyBindings.key_name(key)]
	if String(r["swapped"]) != "":
		note += "（与「%s」互换）" % KeyBindings.label(String(r["swapped"]))
	_bindings_saved(note)


func _bindings_saved(note: String) -> void:
	settings.apply_bindings()
	ui.interact_key = settings.key_text("interact").get_slice(" / ", 0)
	ui.set_keys_hint("%s 移动 · 鼠标环视\n%s 交互 · Esc 暂停" % ["".join([settings.key_text("move_forward").get_slice(" / ", 0), settings.key_text("move_left").get_slice(" / ", 0), settings.key_text("move_back").get_slice(" / ", 0), settings.key_text("move_right").get_slice(" / ", 0)]), ui.interact_key])
	var ok := settings.save_file()
	ui.bindings_saved(settings.bindings, note if ok else note + " · 保存失败")


## Push every stored setting to where it takes effect (presentation and comfort only).
func _apply_settings() -> void:
	if settings.get_int("auto_brightness") == 0: _set_device_brightness(-1)
	audio.volume = float(settings.get_int("vol")) / 100.0
	audio.ambience = settings.get_int("amb") == 1
	ui.apply_glass_settings(settings.values)
	ui.apply_hint_scale(float(GameSettings.SUB_MULT[settings.get_int("sub")]))
	ui.apply_text_scale(settings.get_int("text"))
	ui.apply_menu_scale(settings.get_int("ui_size"))
	ui.apply_touch_scale(settings.get_int("touch_size"), settings.touch_layout)
	ui.set_touch_sprint_mode(settings.get_int("touch_sprint_mode"))
	ui.set_grain(settings.get_int("grain") == 1)
	ui.set_menu_presentation(settings.get_int("reduce_flash") == 1, settings.get_int("menu_orbit") == 1)
	ui.menu_preview.render_options = settings.graphics()
	_menu_fps_capped = false
	ui.scene_post().quality=settings.get_int("lighting_detail")
	ui.scene_post().render_options=settings.graphics()
	ui.scene_post().tick(0)
	ui.scene_post().parameter("brightness",float(settings.get_int("bright"))/100.0)
	player.mouse_sensitivity = 0.0025 * float(settings.get_int("mouse")) / 100.0
	player.touch_sensitivity = 0.004 * float(settings.get_int("touch")) / 100.0
	player.set_keyboard_sprint_mode(settings.get_int("keyboard_sprint_mode"))
	player.view_motion.shake_enabled = settings.get_int("shake") == 1 and settings.get_int("camera_motion") > 0
	player.view_motion.shake_strength = float(settings.get_int("camera_motion")) / 100.0
	if is_instance_valid(_drive_view):
		_drive_view.shake_enabled = player.view_motion.shake_enabled
		_drive_view.shake_strength = player.view_motion.shake_strength
	_apply_graphics()
	RenderQuality.apply_frame_limit(settings.get_int("fps_limit"),settings.get_int("vsync")==1)
	if DisplayServer.is_touchscreen_available():
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE if settings.get_int("auto_land") == 1 else DisplayServer.SCREEN_LANDSCAPE)
	_apply_window_mode()


var _entry_branch: OtherworldBranch


func switch_saved_world(candidate: GameSession, id: String) -> String:
	_entry_branch = candidate.modules.get_module(&"story.otherworld_branch") as OtherworldBranch
	var result := router.switch_to(id)
	_entry_branch = null
	return result


func _configure_world_rendering(world: Node3D) -> void:
	if world is CampusWorld: world.render_options=settings.graphics()
	elif world is OtherworldMazeView:
		var state := _entry_branch if _entry_branch != null else branch()
		if state != null: world.layout = state.layout(world.boss)


## Resize the 3D buffer only. No scene, collision or streaming rebuild on rotation/window resize.
func _resize_render_target() -> void:
	RenderQuality.apply_resolution(get_viewport(), RenderingServer.get_current_rendering_method() in ["mobile", "gl_compatibility"], settings.graphics())


func _apply_graphics() -> void:
	var options:=settings.graphics()
	if options==_graphics_applied: return
	# The worker must finish against its original model/material settings before they change.
	router.stream.clear()
	var model:=int(options.model_detail)
	var q:=int(options.lighting_detail)
	if model != CampusData.selected_model_detail:
		SchoolObjectModels.release_catalogues()
	CampusData.selected_model_detail = model
	CampusData.tier=model if CampusData.tiers_available().has(model) else CampusData.DEFAULT_TIER
	CampusLighting.quality=q
	CampusLighting.shadows_on=options.sun_shadows==1
	CampusLighting.mobile_renderer=RenderingServer.get_current_rendering_method() in ["mobile", "gl_compatibility"]
	RenderQuality.apply(get_viewport(),q,CampusLighting.mobile_renderer,options)
	_apply_torch_quality(q,options)
	var cw:=_campus_world()
	if is_instance_valid(router.resident): router.resident.configure_graphics(options, player.camera)
	# Resident regions (including the active room) already received the
	# settings above. Let their streaming queue commit a complete replacement.
	if cw!=null and not cw.resident:
		cw.configure_rendering(options,player.camera)
		if cw.visual_tier!=CampusData.tier:
			cw.reload_models(player.position)
			_sync_world()
			cw.lighting.apply_quality(player.camera)
	_graphics_applied=options.duplicate()


## The torch is held in the right hand, not at the eye: from there its beam throws visible shadows (from 精细 up).
func _apply_torch_quality(q: int, options: Dictionary = {}) -> void:
	var torch := player.camera.get_node_or_null("Torch") as SpotLight3D
	RenderQuality.apply_torch(torch,q,options)


func _apply_window_mode() -> void:
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if settings.get_int("full_screen") == 1 else DisplayServer.WINDOW_MODE_WINDOWED
	ui.set_fullscreen(settings.get_int("full_screen") == 1)
	if DisplayServer.window_get_mode() != want and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(want)


# ---- global atmosphere A1–A7 (game/features/story/atmos_module.gd, game/presentation/world/campus/atmos_fx.gd) ----

func _atmos_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var dc := _dread_context()
	var cw := _campus_world()
	var fx: AtmosFx = cw.atmos_fx if cw != null else null
	var watcher := patrol()
	_atmos_busy = bool(dc["busy"])
	var ctx := {"scene": session.world_id, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])),
		"day": school().day, "tsec": school().tsec, "viol": school().viol, "busy": bool(dc["busy"]), "an_active": dc["an_active"],
		"an_next": dc["an_next"], "an_next0": dc["an_next0"], "age": dread().t if dread() != null else 0.0, "dread": dread(),
		"prop": null, "prop_ok": false, "sees_shifted": false, "stage": int(school().pressure()["stage"]), "lamps": []}
	if watcher != null:
		ctx["pat"] = {"room": String(watcher.pat["room"]), "walk": watcher.pat["state"] == "walk", "x": float(watcher.pat["x"]), "y": float(watcher.pat["y"])}
	if cw != null and cw.lighting != null and room != null:
		var lamp_points: Array = []
		for l: OmniLight3D in cw.lighting.room_lights:
			lamp_points.append(CampusGeometry.to_world(room, l.position.x, l.position.z))
		ctx["lamps"] = lamp_points
	if fx != null and player.camera != null:
		ctx["prop"] = fx.prop_world()
		ctx["prop_ok"] = fx.can_shift(player.camera)
		ctx["sees_shifted"] = fx.sees_shifted(player.camera)
	return ctx


func _atmos_step(delta: float) -> void:
	var a := atmos()
	if a == null or story().dead:
		return
	a.set_context(_atmos_context())
	a.tick(delta)
	_apply_atmos_events()
	var cw := _campus_world()
	if cw == null:
		return
	if cw.duty != null:
		cw.duty.update(DutyRoster.tier_of(school().tt), (school().day - 1) % 5)
	var fx: AtmosFx = cw.atmos_fx
	if fx == null or player.camera == null:
		return
	if fx.room.is_empty(): fx.setup(cw.layout)
	var r := a.floor_room()
	if not r.is_empty():
		var key := "%d:%s" % [school().day, r["id"]]
		var rec := str(a.shift.get(key, ""))
		var kind: Variant = rec if (rec == "push" or rec == "face") else null
		if kind != fx.shifted:
			fx.apply_shift(kind, a.shift_pose.get(key, {}))
		fx.face_camera(player.camera)
	a.window_look = fx.show_window(a.window, player.camera)


func _apply_atmos_events() -> void:
	var a := atmos()
	if a == null:
		return
	for e: Dictionary in a.take_events():
		match e["kind"]:
			"campus":
				audio.play("campus." + String(e["cue"]), {"pan": float(e["pan"]), "k": float(e["k"]), "lp": float(e["lp"])})
			"duck":
				audio.duck(float(e["sec"]))
			"dread":
				var pl: Dictionary = e["place"]
				audio.play("dread." + String(e["cue"]), {"pan": float(pl["pan"]), "k": float(pl["k"]), "lp": 0.7 if bool(pl["behind"]) else 1.0, "owner": String(e.get("owner", ""))})
			"scene_stop":
				audio.fade_owned("atmos.scene")
			"say":
				ui.show_notice(String(e["text"]))


# ---- the investigation notebook (game/features/story/investigation_module.gd) ----

var _supply_after: Callable


func _guidance_text() -> String:
	if session == null or not session.running or _dead() or opening_busy() or driving() or lan.spectating():
		return ""
	if session.world_id in CampusSpace.SEPARATE or not campus().knows(session.world_id):
		return ""
	var rules := school()
	if rules.inspection_active():
		if rules.inspection["current"].get("proxy", false):
			return "名牌正在替你答到，可以继续调查。"
		return "停在原地，别盯着黑影，等检查结束。"
	if rules.inspection_upcoming():
		if not rules.seat_card.armed.is_empty():
			return "名牌已经立好，可以留在外面继续调查。"
		var here := CampusGeometry.to_world(campus().room(session.world_id), player.position.x, player.position.z)
		if rules.at_my_seat(session.world_id, here):
			return "坐稳，等学生会检查结束。"
		return "检查开始前，回教学楼一楼坐到自己的座位。"
	var inv := investigation()
	inv.set_context(_invest_context())
	return inv.goal()


func _invest_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var bag := items()
	var fac := facilities()
	var rt := routes()
	var ph := phone()
	var cars := garage()
	var has_key := bag != null and bag.has("key")
	var portal: Dictionary = {}
	if fac != null:
		var floors_left: Array = []
		for f: int in FacilitiesModule.BLUEPRINT_FLOORS:
			if not (fac.portal["blueprints"] as Dictionary).has(f):
				floors_left.append(f)
		portal = {"diary": fac.portal["diary"], "sketch": fac.portal["sketch"], "open": fac.portal["open"], "count": fac.blueprint_count(), "floors_left": floors_left, "need": fac.portal_need_text()}
	var cy: Dictionary = {}
	if ph != null:
		cy = {"initialized": ph.device["initialized"], "network": ph.device["network"], "download": ph.device["download"]["status"], "term": ph.termination["status"]}
	var seat: Dictionary = CampusData.campus().get("own_seat", {})
	var near_seat := false
	if session.world_id == "teach1" and not seat.is_empty() and room != null:
		near_seat = CampusGeometry.tile_center(room, int(seat["col"]), int(seat["row"])).distance_to(w) < 24.0
	var weird_now := anomaly()
	var watcher := patrol()
	var idle := not (story().dead or get_tree().paused or ui.choice_open() or ui.terminal_open() or driving() or player.hiding \
		or (weird_now != null and bool(weird_now.an["active"])) or (watcher != null and watcher.local_chase()) or school().inspection_active())
	var row := 1
	if cars != null and not cars.car_right.is_empty():
		row = int(cars.car_right.split(":")[1]) + 1
	return {"day": school().day, "place": school().place_name(session.world_id, float(p[1]), w), "has_key": has_key, "has_phone": bag != null and bag.has("phone"),
		"reader": school().name_card_seat() if is_instance_valid(lan) and lan.playing() else "solo",
		"paper_goal": school().seat_card.gate_goal(),
		"paper_debt": school().seat_card.outstanding(),
		"paper_trial": school().seat_card.trial_done(),
		"radio_goal": broadcast().notebook_goal(bag.has, school().day) if broadcast() != null and bag != null else "",
		"exchange_goal": exchange().notebook_goal() if exchange() != null else "",
		"has_coin": bag != null and bag.has("coin"), "can_take_pill": bag != null and bag.can_add("pill"),
		"car": talent().car(has_key) if talent() != null else {"ok": has_key, "via": "key" if has_key else ""}, "car_tried": cars.car_tried.size() if cars != null else 0,
		"car_used": cars != null and cars.car_used, "hacked": rt != null and rt.hacked, "data": rt != null and rt.data_synced,
		"face_done": int(rt.face_quiz.get("done", -1)) if rt != null and not rt.face_quiz.is_empty() else -1,
		"spot_comp": fac != null and fac.spots.has("comp"), "spot_data": fac != null and fac.spots.has("data"), "portal": portal, "cyber": cy,
		"desk_ok": idle and near_seat, "car_row": row}


func _record_identity_cards() -> void:
	var cards := items().take_identity_cards()
	for id: String in cards:
		_record({"id": id, "text": String(CampusData.campus()["items"][id]["d"]), "source": "实验楼三楼 · 网络中心", "kind": "线索"})
	if not cards.is_empty(): save_game(true)


func _record(e: Dictionary) -> void:
	var inv := investigation()
	if inv == null:
		return
	inv.set_context(_invest_context())
	inv.record(String(e["id"]), String(e["text"]), String(e.get("record_kind", e.get("kind", "事实"))), String(e.get("source", "")))
	_remember_note(String(e["id"]))
	if e["id"] == "parking": school().seat_card.check_counterfoil(school().active_seconds)


func _invest_do(action: Callable) -> void:
	var inv := investigation()
	if inv == null:
		return
	inv.set_context(_invest_context())
	action.call(inv)
	_apply_invest_events()


func _apply_invest_events() -> void:
	var inv := investigation()
	if inv == null:
		return
	for e: Dictionary in inv.take_events():
		match e["kind"]:
			"stair_promise":
				school().seat_card.stair_promise = true
			"say":
				ui.show_notice(String(e["text"]))
			"save":
				save_game(true)
			"spots":
				if facilities() != null:
					for n: String in e["names"]:
						facilities().spots[n] = true
			"outing":
				school().grant_outing(false)
				for line: String in school().take_notices():
					ui.show_notice(line)
			"chalk":
				if items() != null and not items().has("chalk"):
					items().add("chalk")
			"supply":
				if items() != null and items().add("pill"):
					if bool(e["pay"]):
						items().remove("coin")
					else:
						school().advance_game_time(6.0)
			"continue":
				if _supply_after.is_valid():
					var after := _supply_after
					_supply_after = Callable()
					after.call()
			"choice":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var i2 := investigation()
					if i2 != null and mine == _choice_count:
						i2.set_context(_invest_context())
						i2.choose(index)
						_apply_invest_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"], false)


func _show_notes(query: String = "") -> void:
	var inv := investigation()
	if inv == null or ui.loading() or story().over() or opening_busy():
		return
	if ui._mode == "play" and not ui.notes_open(): _lock_document()
	inv.set_context(_invest_context())
	var routes := inv.routes()
	var focus := inv.current_focus()
	if not routes.any(func(r: Array) -> bool: return r[0] == focus):
		focus = "car" if routes.any(func(r: Array) -> bool: return r[0] == "car") else ""
	_load_memory()
	if not lan.playing():
		for id: String in Recollection.PIECES: _remember_note(id)
	var listing := inv.list(query)
	var background := ""
	if campus().knows(session.world_id):
		background = OpeningStory.background(session.character_id, is_instance_valid(lan) and lan.playing())
	var actions: Array = []
	if ui._mode == "play":
		actions = [["map", "地图"], ["think", "逃生思路"]]
		if school().at_card_seat(): actions.append(["seat_card", "查看名牌"])
	ui.show_notes({"actions": actions, "goal": inv.goal(), "focus": focus, "routes": routes, "recent": listing["recent"], "groups": listing["groups"],
		"progress": inv.progress(), "found": listing["found"], "query": query, "recollection": recollection.view(),
		"landmark": inv.paper_landmark(), "background": background,
		"seat_record": school().seat_card.journal(), "duty": school().duty_summary(), "permanent": bool(patrol().pat["permanent"])})


func _notes_focus(route: String) -> void:
	if is_instance_valid(lan) and lan.playing():
		_map_route = ""
		lan.send("notes_focus", {"route": route})
		return
	var inv := investigation()
	if inv != null and inv.set_focus(route):
		_map_route = ""
		save_game()
		_show_notes(ui.notes_panel.search.text if ui.notes_open() else "")


# ---- the map page (game/features/campus/exploration_module.gd, game/presentation/ui/map_view.gd) ----

var _map_route := ""


func _map_scale() -> float:
	return float(CampusData.layout("out")["SC"]) * CampusGeometry.U2M


func _floor_map_turn(room: Dictionary) -> int:
	var id := String(room["id"])
	if is_instance_valid(router.resident) and router.resident.space.contains(id):
		return posmod(roundi(router.resident.space.frame(id).basis.get_euler().y / (PI * .5)), 4)
	return posmod(int(room.get("campus_turn", 0)), 4)


func _map_landmark(destination: String) -> Dictionary:
	if destination == "gate_w":
		return {"name": "西小门", "point": CampusGeometry.gate_center(CampusData.campus(), "w") / float(CampusData.layout("out")["SC"])}
	for site: Dictionary in CampusData.campus_map()["objects"]:
		if site["id"] == destination:
			return {"name": site["name"], "point": Vector2(site["x"], site["y"]) + Vector2(site["w"], site["h"]) * .5}
	return {}


func _lock_document() -> void:
	player.enabled = false
	player.clear_input(true)
	ui.clear_touch(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_document() -> void:
	if ui._mode == "play" and session != null and not opening_busy() and not story().over() and not ui.choice_open():
		if is_instance_valid(lan) and lan.playing():
			lan._sync_input()
		elif session.running and not get_tree().paused:
			player.enabled = not driving() and not knife_flow.captured() and not _paper_owns_input()
		if player.enabled:
			_resume_mouse()


func _explore_step(delta: float) -> void:
	var ex := exploration()
	var room: Variant = campus().room(session.world_id)
	if ex == null or room == null or story().dead or get_tree().paused:
		return
	var p: Array = player.capture_pose()["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var rid := session.world_id
	ex.set_context({"scene": rid, "x": w.x, "y": w.y, "door_open": func(c: int, r: int) -> bool: return campus().is_open(CampusGeometry.door_key(campus().room(rid), c, r))})
	ex.tick(delta)


## The mark of a tile on a sketch (exploration-map.js label).
func _map_label(r: Dictionary, c: int, row: int) -> String:
	var key := "%s:%d:%d" % [r["id"], c, row]
	var ch := String(r["grid"][row]).substr(c, 1)
	if ch == "." and CampusObservations.INDOORS.has(r.id):
		var site: Array = CampusObservations.INDOORS[r.id]
		if c == site[0] and row == site[1] and investigation().visible("campus:" + String(r.id)): return "记"
	var bag := items()
	if bag != null and bag.desk_used.has(key):
		return "✓"
	if ch == "=":
		if campus().is_open(key):
			return "开"
		return "锁" if CampusData.campus().get("door_locks", {}).has(key) else "门"
	if ch == "V":
		return "×" if garage() != null and garage().car_tried.has("%d:%d" % [c, row]) else "车"
	if ch == "K" and r.get("host") == "lab" and facilities() != null and (facilities().portal["blueprints"] as Dictionary).has(int(r.get("floor", 0))):
		return "✓"
	return MapView.static_mark(ch)


func _show_map(selected: String = "", route: String = "") -> void:
	if session == null or ui.loading() or story().over() or opening_busy() or phone_open() or ui.terminal_open() or ui.choice_open(): return
	if inception_flow.here():
		ui.show_notice("我：这里没有地图。走廊一直在变。")
		return
	if maze_flow.here():
		ui.show_notice("我：打开地图，纸上什么也没有。这里不在任何一张图上。")
		return
	var ex := exploration()
	if ex == null:
		return
	if not is_instance_valid(ui.map_panel) or not ui.map_panel.visible:
		_play_hand_action("map", "map")
	var here_room: Variant = campus().room(session.world_id)
	if here_room != null:
		var p0: Array = player.capture_pose()["position"]
		var w0 := CampusGeometry.to_world(here_room, float(p0[0]), float(p0[2]))
		var rid0 := session.world_id
		ex.set_context({"scene": rid0, "x": w0.x, "y": w0.y, "door_open": func(c: int, r: int) -> bool: return campus().is_open(CampusGeometry.door_key(campus().room(rid0), c, r))})
		ex.observe()
	var ids := ex.rooms()
	if selected.is_empty():
		selected = session.world_id if session.world_id in ids else "campus"
	if selected != "campus" and not ids.has(selected):
		selected = "campus"
	var options: Array = [["campus", "校园卫星图"]]
	for id: String in ids:
		options.append([id, String(campus().room(id)["name"]) + ("　· 你在这里" if id == session.world_id else "")])
	var pose := player.capture_pose()
	var yaw_ang := CampusGeometry.ang_from_yaw(float(pose["yaw"]))
	if is_instance_valid(ui.notes_panel): ui.notes_panel.hide()
	_lock_document()
	if selected == "campus":
		var notebook := investigation()
		notebook.set_context(_invest_context())
		var known := notebook.routes()
		var focus := notebook.map_focus(_map_route if route.is_empty() else route)
		if not route.is_empty() and focus == route: _map_route = route
		var destination := notebook.map_destination(focus)
		var out := CampusData.layout("out")
		var me := Vector2.INF
		var p: Array = pose["position"]
		var facing := yaw_ang
		var at := Vector3(p[0], p[1], p[2])
		if session.world_id == "out":
			me = Vector2(at.x, at.z) / _map_scale()
		elif is_instance_valid(router.resident) and router.resident.space.contains(session.world_id):
			var frame := router.resident.space.frame(session.world_id)
			var campus_at := frame * at
			var look := frame.basis * Vector3(cos(yaw_ang), 0.0, sin(yaw_ang))
			me = Vector2(campus_at.x, campus_at.z) / _map_scale()
			facing = atan2(look.z, look.x)
		var plan := CampusData.campus_map().duplicate()
		var landmark := _map_landmark(destination)
		var head := "你在%s　北 ↑" % (String(here_room["name"]) if here_room != null else "校园室外")
		var note := notebook.goal(focus) if not focus.is_empty() else "可跟进%s。" % "、".join(known.map(func(lead: Array) -> String: return String(lead[1])))
		if not landmark.is_empty():
			plan["target"] = landmark["point"]
			var action := ""
			if focus == "identity":
				action = "找柜台上的底联" if destination == "guard" else ("沿闸机旁的白线向外走" if school().seat_card.clearance == 1 else "到闸机前交底联")
			elif destination == "guard":
				action = "到柜台核对点名底联"
			var bearing := MapView.landmark_note(landmark["name"], plan["target"] - me, here_room != null, action)
			note = bearing if not action.is_empty() else bearing + "\n" + note
		plan["me"] = me
		plan["ang"] = facing
		var observations := PackedVector2Array()
		for site: Dictionary in campus().observations("out"):
			if notebook.visible("campus:" + String(site.id)):
				var observed_at: Vector2 = site.anchor
				observations.append(CampusGeometry.to_world(null, observed_at.x, observed_at.y) / float(out["SC"]))
		if not observations.is_empty():
			plan["observations"] = observations
			note += "\n空心方框是已经查过的现场。"
		var view := ui.open_map(options, selected, head, note, known, focus)
		view.show_plan(plan)
		return
	var r: Dictionary = campus().room(selected)
	var hereb := selected == session.world_id
	var north: String = ["↑", "→", "↓", "←"][_floor_map_turn(r)]
	var view2 := ui.open_map(options, selected, "%s　北 %s　%s已看清 %d%%" % [r["name"], north, "你在这一层　" if hereb else "", ex.percent(selected)],
		"空白处还没看到过。桌、柜、架表示看见过的家具。\n梯 楼梯　电 电梯　廊 连廊　出 出口　锁 门锁着　✓ 已解决　留 有东西没拿　× 钥匙不匹配　记 已记入笔记")
	var me2 := Vector2.ZERO
	if hereb:
		var p2: Array = pose["position"]
		me2 = CampusGeometry.to_world(r, float(p2[0]), float(p2[2]))
	view2.show_floor(r, ex.seen(selected), _map_label, me2, yaw_ang, hereb)


# ---- the phone shell (game/presentation/ui/phone_panel.gd, game/features/phone/plane_game.gd) ----

var _phone_panel: PhonePanel
var _phone_random := RandomNumberGenerator.new()


func phone_open() -> bool:
	return _phone_panel != null and _phone_panel.visible


func _ensure_phone_panel() -> void:
	if _phone_panel != null:
		return
	_phone_panel = PhonePanel.new()
	_phone_panel.app_selected.connect(_phone_select)
	_phone_panel.action_pressed.connect(_phone_action)
	_phone_panel.flap.connect(_phone_flap)
	_phone_panel.closed.connect(_close_phone)
	_phone_panel.shoot_pressed.connect(_shoot)
	_phone_panel.flash_pressed.connect(func() -> void:
		if camera() != null:
			camera().toggle_flash()
			_phone_paint())
	ui.add_world_sheet(_phone_panel)


func _open_phone() -> void:
	var net := phone()
	if net == null or phone_open():
		return
	net.set_context(_phone_context())
	if not net.available():
		ui.show_notice("手机已断电 · 充到 5% 后自动开机" if items() != null and items().has("phone") else "没有手机")
		return
	_ensure_phone_panel()
	ui.hide_bag()
	_lock_document()
	net.plane.reset()
	_phone_panel.screen.game = net.plane
	_phone_panel.hint.text = ("点屏幕往上飘" if ui.touch_enabled() else "空格 / W 往上飘") + " · " + ("点「收起」" if ui.touch_enabled() else "Esc 收起")
	_phone_panel.visible = true
	audio.play("ui.click")
	_phone_select(net.page)


func _close_phone(dark: bool = false) -> void:
	if not phone_open():
		return
	_phone_panel.close_photo()
	_phone_panel.visible = false
	if is_instance_valid(lan) and lan.playing() and phone().page == "plane":
		lan.close_game()
		phone().page = "home"
	if dark and not story().dead:
		ui.show_notice("我：屏幕一下子黑了。我抬起头。")
	if session != null and session.running and not get_tree().paused and not story().dead and not ui.choice_open() and not ui.terminal_open():
		player.enabled = true
		_resume_mouse()


func _phone_danger() -> bool:
	var weird := anomaly()
	var watcher := patrol()
	return (weird != null and bool(weird.an["active"])) or (watcher != null and watcher.local_chase())


func _phone_select(app: String) -> void:
	var net := phone()
	if app == "plane" and _phone_danger():
		ui.show_notice("遇险时不能玩纸飞机")
		app = "home"
	if is_instance_valid(lan) and lan.playing():
		if net.page == "plane" and app != "plane": lan.close_game()
		if app == "plane" and net.page != "plane": lan.send("game_start", {"game": "plane"})
	net.page = app
	_phone_paint()


func _phone_action(action: String) -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.send("phone", {"operation": action})
		return
	var net := phone()
	net.set_context(_phone_context())
	match action:
		"wireless":
			net.toggle_wireless()
		"download":
			net.toggle_download()
		"navigation":
			if not net.download_map(): ui.show_notice("下载需要校园网络及充足电量")
		"sync":
			net.set_context(_phone_context())
			if not net.available() or not bool(net.device["network"]):
				ui.show_notice("手机需要电量与学校网络连接")
			elif routes() != null:
				routes().sync("phone")
				_apply_route_events(routes())
	_apply_phone_events()
	_phone_paint()


var _studio: PhotoStudio
var _shooting := false


func _camera_context() -> Dictionary:
	var weird := anomaly()
	var bag := items()
	var feet := player.position
	var point := CampusGeometry.to_world(campus().room(session.world_id), feet.x, feet.z)
	return {"an": String(weird.an["id"]) if weird != null and bool(weird.an["active"]) else "", "gaze": gaze() != null and not gaze().current().is_empty(),
		"crowd": lift_crowd() != null and lift_crowd().active(), "day": school().day, "tsec": school().tsec, "place": school().place_name(session.world_id, feet.y, point),
		"clock": bag != null and bag.has_clock()}


## camera.js shoot: the lens image without the interface, the flash, the extra layer, then the album.
func _shoot() -> void:
	var cam := camera()
	if cam == null or _shooting or not phone_open() or story().dead:
		return
	_shooting = true
	cam.set_context(_camera_context())
	var plan := cam.plan()
	var root_ui: CanvasItem = ui.get_node("Root")
	root_ui.visible = false
	await RenderingServer.frame_post_draw
	var lens: Image = get_viewport().get_texture().get_image()
	root_ui.visible = true
	if _studio == null:
		_studio = PhotoStudio.new()
		add_child(_studio)
	var photo: Image = await _studio.compose(lens, plan)
	_shooting = false
	if cam == null or session == null or camera() != cam or story().dead:
		return
	var b64 := ""
	if photo != null and not photo.is_empty():
		b64 = Marshalls.raw_to_base64(photo.save_jpg_to_buffer(0.6))
	var seen := false
	if bool(plan["flash"]):
		ui.flash_screen(settings.get_int("reduce_flash") == 1)
		if is_instance_valid(lan) and lan.playing(): lan.send("camera_flash")
		elif patrol() != null:
			patrol().set_context(_patrol_context(campus().room(session.world_id), player.capture_pose()))
			seen = patrol().camera_flash(CameraModule.FLASH_SEE, CameraModule.FLASH_LOCK)
			for e: Dictionary in patrol().take_events():
				ui.show_notice(String(e["text"]))
	cam.set_context(_camera_context())
	cam.add_photo(plan, b64, seen)
	if is_instance_valid(lan) and lan.playing(): lan.save_album()
	audio.play("ui.click")
	for e: Dictionary in cam.take_events():
		match e["kind"]:
			"say":
				ui.show_notice(String(e["text"]))
			"record":
				_record(e)
			"fact":
				fact({"kind": "photo", "an": e["an"], "flash": e["flash"], "seen": e["seen"]})
	_phone_paint()


func _phone_flap() -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.game_input("flap")
		return
	var net := phone()
	if net != null and phone_open() and net.page == "plane":
		if net.plane.flap():
			pass
		audio.play("ui.click")


func _phone_copy() -> String:
	var net := phone()
	var d: Dictionary = net.device
	var w: Dictionary = d["wireless"]
	var copy := ""
	match net.page:
		"xor": copy = net.xor_screen()
		"navigation":
			copy = "已下载离线地图。驾驶时显示里程、方向、前方路口与警告。没电时请看路牌。" if d.get("road_map",false) else "接入校园网后下载公路地图，消耗 1% 电量。断网后仍可导航。"
		"home":
			copy = "工具查看时不能移动，世界仍在运行。收起手机后，后台任务继续。原教室的充电速度比机房接线快，运行无线任务会增加耗电。"
		"wireless":
			if w["status"] == "complete":
				copy = "无线接入完成。定位与门禁同步已解锁；不再暴露新位置，已发出的情报不会撤回。"
			elif w["status"] == "idle":
				copy = "接入学校无线网络通常需要几分钟，执行期间耗电翻倍。"
			else:
				copy = ("已暂停" if w["status"] == "paused" else "正在接入") + " · %d%% · 剩余 %d 秒" % [floori(float(w["elapsed"]) / float(w["target"]) * 100.0), ceili(net.wireless_remaining())]
			if w["status"] != "complete":
				copy += "\n\n破解每累计 15 运行秒暴露一次当时的位置，巡察者会来搜查；坐下、假条和外出登记不能豁免。"
				if w["status"] == "running":
					copy += "\n下次暴露：%d 秒；收起手机仍会继续。" % ceili(PhoneEnergy.next_signal_in(w))
				if w["status"] == "paused":
					copy += "\n暴露计时已暂停，已发出的位置信息不会撤回。"
			if talent() != null and talent().has("tech") and w["status"] != "complete":
				copy += " 科技党的手机耗电翻倍。"
		"location":
			copy = "巡察查询：" + (patrol().location_label() if patrol() != null and bool(d["network"]) else "尚未接入学校网络")
		"sync":
			copy = "门禁数据已经同步。" if routes() != null and routes().data_synced else ("仍需先在网络中心写入白名单；联网手机可以完成同步。" if bool(d["network"]) else "先接入学校网络。")
		"container":
			var dl: Dictionary = d["download"]
			if dl["status"] == "complete":
				copy = "模拟 Kali Linux 容器已就绪，可在机房电脑旁打开终端。"
			elif dl["status"] == "idle":
				copy = "无线接入完成后，自动安装容器。"
			else:
				copy = ("安装已暂停 " if dl["status"] == "paused" else "容器安装 ") + "%d%% · 剩余 %d 秒" % [floori(float(dl["elapsed"]) / 60.0 * 100.0), ceili(net.task_remaining("download"))]
			if net.termination["status"] == "accepted":
				copy += "\n服务器停机剩余 %d 运行秒。" % ceili(float(net.termination["remaining"]))
	return copy


func _phone_clock() -> void:
	if not phone_open() or phone() == null: return
	var d: Dictionary = phone().device
	_phone_panel.status.text = "%s · 电量 %d%% · %s%s" % [SchoolClock.fmt_clock(atmosphere_view.clock_minutes(school().tsec)), floori(float(d["battery"])), "学校网络已连接" if d["network"] else "尚未联网", " · 耗电 ×2" if talent() != null and talent().has("tech") else ""]


func _phone_paint() -> void:
	var net := phone()
	if net == null or not phone_open():
		return
	var d: Dictionary = net.device
	_phone_panel.battery(float(d["battery"]))
	_phone_clock()
	_phone_panel.copy.text = _phone_copy() if net.page != "plane" else ""
	var action := ""
	var label := ""
	var disabled := false
	match net.page:
		"navigation":
			action = "navigation"
			disabled = d.get("road_map",false) or not d.network or d.battery <= 1
			label = "已下载" if d.get("road_map",false) else ("下载离线地图" if d.network else "等待联网")
		"wireless":
			var ws := String(d["wireless"]["status"])
			action = "wireless"
			disabled = ws == "complete"
			label = "暂停任务" if ws == "running" else ("开始接入" if ws == "idle" else ("已连接" if ws == "complete" else "继续任务"))
		"container":
			var ds := String(d["download"]["status"])
			action = "download"
			disabled = not ["running", "paused"].has(ds)
			label = "暂停下载" if ds == "running" else ("继续下载" if ds == "paused" else ("已安装" if ds == "complete" else "等待联网"))
		"sync":
			action = "sync"
			label = "同步门禁数据"
	if net.page == "camera" and camera() != null:
		_phone_panel.copy.text = camera().copy_text()
		_phone_panel.show_album(camera().photos, camera().flash)
	_phone_panel.select(net.page, action, label, disabled)
	_phone_panel.screen.queue_redraw()


func _phone_shell_step(delta: float) -> void:
	var net := phone()
	var ends := net.plane.tick(delta, float(school().pressure()["rest"]), _phone_random.randf, wuda_kid().action_cooldown_mul())
	for e: Dictionary in ends:
		if float(e["gain"]) > 0.0:
			school().change_san(float(e["gain"]), -INF, 100.0)
			ui.show_notice("纸飞机 · 得分 %d" % int(e["score"]))
		audio.play("ui.click")
	if not phone_open():
		return
	var danger := net.page == "plane" and _phone_danger()
	if story().dead or danger or ui.choice_open() or ui.terminal_open() or school().inspection_active() or not net.available():
		_close_phone(danger and not story().dead)
		return
	_phone_paint()


# ---- the snake game at the lab computer (game/features/phone/snake_game.gd, game/presentation/ui/snake_panel.gd) ----

var _snake := SnakeGame.new()
var _snake_panel: SnakePanel
var _snake_random := RandomNumberGenerator.new()


func snake_open() -> bool:
	return _snake.on


func _start_snake() -> void:
	if _snake_panel == null:
		_snake_panel = SnakePanel.new()
		_snake_panel.turned.connect(func(d: Vector2i) -> void:
			if is_instance_valid(lan) and lan.playing(): lan.snake_turn(d)
			else: _snake.turn(d))
		_snake_panel.closed.connect(_stop_snake)
		ui.get_node("Root").add_child(_snake_panel)
		_snake_panel.board.game = _snake
		_snake_panel.game = _snake
	_snake.start(func() -> float: return _snake_random.randf())
	player.enabled = false
	player.clear_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_snake_panel.hint.text = ("方向键或在画面上滑动转向 · 点「离开」退出" if ui.touch_enabled() else "WASD / 方向键转向 · Esc 退出") + " · 玩一会儿，缓口气"
	_snake_panel.visible = true
	audio.play("ui.click")


## Leaving the game (Esc, the exit button): the score earns rest. cancelled: a session end, no reward.
func _stop_snake(cancelled: bool = false) -> void:
	if not _snake.on:
		return
	if is_instance_valid(lan) and lan.playing():
		if not cancelled: lan.close_game()
		_snake.cancel()
		if _snake_panel != null: _snake_panel.hide()
		lan._sync_input()
		return
	var gain := _snake.gain(float(school().pressure()["rest"])) if not cancelled and school() != null else 0.0
	var score := _snake.score
	_snake.cancel()
	if _snake_panel != null:
		_snake_panel.visible = false
	if cancelled:
		return
	fact({"kind": "snake", "score": score})
	if gain > 0.0:
		school().change_san(gain, -INF, 100.0)
		ui.show_notice("游戏结束 · 得分 %d" % score)
	if session != null and session.running and not get_tree().paused and not story().dead:
		player.enabled = true
		_resume_mouse()


func _snake_step(delta: float) -> void:
	if not _snake.on:
		return
	if story().dead:
		_stop_snake(true)
		return
	var key := Vector2i.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		key = Vector2i(0, -1)
	elif Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		key = Vector2i(0, 1)
	elif Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		key = Vector2i(-1, 0)
	elif Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		key = Vector2i(1, 0)
	if is_instance_valid(lan) and lan.playing():
		if key != lan._snake_direction:
			lan._snake_direction = key
			lan.snake_turn(key)
	else: _snake.tick(delta, key, func() -> float: return _snake_random.randf())
	if _snake_panel != null:
		_snake_panel.board.queue_redraw()


# ---- score, grade and clear records (game/features/progress/run_score_module.gd, run_log.gd, run_records.gd) ----

var _runlog := RunLog.new(CampusData.rooms())
var _last_result: Dictionary = {}
var _runs_store: RunRecords
var _runs_path := ""
var _ach_logged := 0


## The clear records of this device (next to the saves).
func runs() -> RunRecords:
	var dir := saves.side_path("records")
	if _runs_store == null or _runs_path != dir:
		_runs_store = RunRecords.new(dir)
		_runs_path = dir
	return _runs_store


func _score_fact(f: Dictionary) -> void:
	var sm := runscore()
	if sm == null:
		return
	sm.fact(f)
	match String(f["kind"]):
		"lesson":
			if bool(f.get("correct", false)):
				sm.add_clue("lesson", school().day)
		"ending":
			_runlog.point(true)
			if not bool(f.get("fake", false)):
				_runlog.event("ending", "结局" + String(f["id"]), 0)
		"death":
			_runlog.event("death", "死去，又在座位上惊醒" if bool(f.get("wake", false)) else "死亡", 0)
		"rest":
			_runlog.event("rest", String(FacilitiesModule.SAN_ACTS.get(String(f["key"]), {}).get("n", "休息")), 0)
		"garage":
			_runlog.event("garage", "手电照退了车库里的东西" if f.get("what") == "torch" else "开走了车", 0)
		"specialDay":
			_runlog.event("day", "特殊的上学日", 0)
		"day":
			_runlog.event("day", "第 %d 天" % int(f["day"]), 0)


func _runlog_room(id: String) -> void:
	var r: Variant = campus().room(id)
	_runlog.scene = id
	_runlog.point(true)
	_runlog.event("room", "进入 " + (String(r.get("name", id)) if r != null else id), 0)


func _score_step(delta: float) -> void:
	var sm := runscore()
	if sm == null or story().dead:
		return
	sm.observe_san(school().san)
	if items() != null:
		if items().has("roomkey"):
			sm.add_clue("roomkey", school().day)
		if items().has("atlas"):
			sm.add_clue("atlas", school().day)
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	sm.zone_tick(delta, session.world_id, w if room == null else Vector2(-1e9, -1e9))
	if not sm.on_event.is_valid():
		sm.on_event = func(kind: String, text: String, pts: int) -> void: _runlog.event(kind, text, pts)
	var watcher := patrol()
	_runlog.now_s = session.clock.active_seconds
	_runlog.scene = session.world_id
	_runlog.pos = w
	_runlog.ang = CampusGeometry.ang_from_yaw(float(pose["yaw"]))
	_runlog.day = school().day
	_runlog.tsec = school().tsec
	var fresh: Array = []
	var ach := achievements()
	if ach != null:
		for id: String in ach.run_new:
			fresh.append(String(AchievementsModule.LIST[id][1]))
	var pstate := {}
	if watcher != null:
		pstate = {"walk": watcher.pat["state"] == "walk", "room": String(watcher.pat["room"]), "x": float(watcher.pat["x"]), "y": float(watcher.pat["y"])}
	if _runlog.tick(delta, pstate, fresh):
		_persist_replay_checkpoint()


## Speedruns keep their replay in memory until a clear adds it to the records.
## Only an ordinary run owns the checkpoint used to resume an ordinary save.
func _persist_replay_checkpoint(clear: bool = false) -> void:
	if speedrun.run.is_empty():
		if clear:
			_write_side("runlog_cur.json", null)
		else:
			# Preserve the last replay if storage fills or the app is interrupted.
			var path := saves.side_path("runlog_cur.json")
			var temporary := path + ".tmp"
			DirAccess.make_dir_recursive_absolute(path.get_base_dir())
			var file := FileAccess.open(temporary, FileAccess.WRITE)
			if file == null:
				push_warning("无法写入本局回放，已保留上次进度。")
				return
			file.store_string(JSON.stringify(_runlog.pack(), "", false))
			file.flush()
			var error := file.get_error()
			file.close()
			if error != OK or DirAccess.rename_absolute(temporary, path) != OK:
				DirAccess.remove_absolute(temporary)
				push_warning("回放保存失败，已保留上次进度。")


## Everything the ending's score needs from the other modules.
func _score_context() -> Dictionary:
	var sm := runscore()
	var ach := achievements()
	var run_ach: Array = []
	var new_ach: Array = []
	var ach_rows: Array = []
	if ach != null:
		for id: String in ach.run_new:
			run_ach.append(id)
			new_ach.append(id)
			if not AchievementsModule.SCORELESS.has(id):
				ach_rows.append({"name": "%s · %s" % [AchievementsModule.TIERS[AchievementsModule.LIST[id][0]]["name"], AchievementsModule.LIST[id][1]], "pts": int(AchievementsModule.TIERS[AchievementsModule.LIST[id][0]]["pts"])})
	var extra: Array = []
	if anomaly() != null:
		extra.append_array(anomaly().clues.keys())
	if routes() != null:
		extra.append_array(routes().clues.keys())
	var rta := 0.0
	var mode := "normal"
	if not speedrun.run.is_empty() and speedrun.run.get("ms") != null:
		mode = "speedrun"
		rta = float(speedrun.run["ms"]) / 1000.0
	return {"achievements": ach_rows, "san": school().san, "explore": sm.explore(exploration(), extra), "diff": story().diff, "talent": talent().id if talent() != null else "none",
		"day": school().day, "clock": school().tsec, "active": session.clock.active_seconds, "rta": rta, "mode": mode, "run_ach": run_ach, "new_ach": new_ach, "version": "godot"}


## At a clear: the score, the time score and the grade; a rated run goes into the records with its replay.
func _score_ending(id: String, title: String) -> Dictionary:
	var sm := runscore()
	if sm == null:
		return {}
	var ctx := _score_context()
	ctx["route_name"] = title.replace(" ", "")
	var res := sm.finish({"id": id, "legit": true}, ctx)
	var dlc:=rules_dlc_flow.module()
	if dlc.active():
		dlc.set_context(rules_dlc_flow.context())
		res["rated"]=bool(res["rated"]) and not bool(dlc.state["tainted"])
		res["debug"]=not bool(res["rated"])
		if res["rated"]:
			res.merge({"variant":RulesDlcModule.VARIANT,"variantName":"规则怪谈","variantGroup":dlc.state["bundle"]})
	if bool(res.get("rated", false)):
		var pack := _runlog.finish()
		if exploration() != null:
			pack["sketch"] = exploration().capture().get("seen", {})
		res["id"] = runs().add(res, pack)
		_persist_replay_checkpoint(true)
	return res


func _score_death() -> void:
	var sm := runscore()
	if sm == null:
		return
	sm.death_line(_score_context())
	_runlog.discard()
	_persist_replay_checkpoint(true)


## The result page after a clear (ending card → 结算).
func _open_results() -> void:
	if _last_result.is_empty():
		return
	var m := _last_result
	var rec := runs().get_record(String(m.get("id", ""))) if String(m.get("id", "")) != "" else {}
	ui.show_results(rec if not rec.is_empty() else m, {"replay": runs().replay(String(m.get("id", ""))) if String(m.get("id", "")) != "" else {},
		"back_label": "回到主菜单"})
	_wire_results(_results_back)


var _results_back_to: Callable


## The main menu's 通关记录: the list; a row opens the result page, whose 回放 / 足迹图 open the viewer.
func _open_records() -> void:
	var panel := ui.show_records(runs(), CampusData.rooms())
	if not panel.detail_requested.is_connected(_record_detail):
		panel.detail_requested.connect(_record_detail)
		panel.sample_requested.connect(func(g: String) -> void:
			var m := ScoreRules.sample_meta(g, "car")
			m["routeName"] = String(RoutesModule.ENDINGS["car"]["t"]).replace(" ","")
			m["source"] = "archive"
			panel.visible = false
			ui.show_results(m, {"back_label": "返回记录", "silent": true})
			_wire_results(func() -> void:
				ui.hide_results()
				panel.reopen()))


func _record_detail(id: String) -> void:
	var rec := runs().get_record(id)
	if rec.is_empty():
		return
	ui.records_panel.visible = false
	ui.show_results(rec, {"replay": runs().replay(id), "back_label": "返回记录", "silent": true})
	_wire_results(func() -> void:
		ui.hide_results()
		ui.records_panel.reopen())


## The result page's buttons: back (where to go), and the viewers of the record.
func _wire_results(back: Callable) -> void:
	var rp := ui.results_panel
	for sig: Signal in [rp.back_pressed, rp.footprint_pressed, rp.replay_pressed]:
		for c in sig.get_connections():
			sig.disconnect(c["callable"])
	rp.back_pressed.connect(back)
	var panel := ui.ensure_records(runs(), CampusData.rooms())
	rp.footprint_pressed.connect(func(rid: String) -> void:
		ui.hide_results()
		panel.open_view(rid, true))
	rp.replay_pressed.connect(func(rid: String) -> void:
		ui.hide_results()
		panel.open_view(rid, false))


func _results_back() -> void:
	ui.hide_results()
	if _results_back_to.is_valid():
		var f := _results_back_to
		_results_back_to = Callable()
		f.call()
	else:
		return_to_menu()


func _death_score_line() -> String:
	var dl := runscore().last_death_line() if runscore() != null else {}
	if dl.is_empty() or not dl.has("total"):
		return ""
	return "调试局 · 不计分" if bool(dl.get("debug", false)) else "本局积分 %d · 探索度 %d%%" % [int(dl["total"]), int(dl["explore"])]


# ---- the protagonist's muttering (game/features/story/mono_module.gd) ----

func _mono_step(delta: float) -> void:
	var m := mono()
	if m == null or story().dead:
		return
	var room: Variant = campus().room(session.world_id)
	var p: Array = player.capture_pose()["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var day_rules := school()
	m.set_context({"scene": session.world_id, "x": w.x, "y": w.y, "tile": CampusGeometry.tile_at(room, w) if room != null else "", "san": day_rules.san,
		"night": SchoolClock.is_night(day_rules.tsec), "busy": bool(_dread_context()["busy"]),
		"seated_class": day_rules.seated and SchoolClock.need_where(day_rules.tsec) == "教室"})
	m.tick(delta)
	for e: Dictionary in m.take_events():
		ui.show_notice(String(e["text"]))


# ---- classmates (game/features/school/classmates_module.gd) ----

var _mates_nodes: ClassmatesView
var _mates_key := ""
var _atmos_busy := false


func _classmates_step(delta: float) -> void:
	var mates := classmates()
	if mates == null:
		return
	var room: Variant = campus().room(session.world_id)
	var p: Array = player.capture_pose()["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var day_rules := school()
	mates.tick(session.world_id, w, day_rules.viol, story().dead)
	for e: Dictionary in mates.take_events():
		ui.show_notice(String(e["text"]))
	var d: Variant = mates.state.get("door")
	if bool(mates.state.get("blocking", false)) and d is Dictionary and room != null:
		campus().force_close(CampusGeometry.door_key(room, int(d["c"]), int(d["r"])))
	var drain := mates.pressure(session.world_id, day_rules.viol)
	if drain > 0.0 and not story().dead and day_rules.san > 1.0:
		day_rules.change_san(-drain * delta, 1.0)
	_show_classmates(mates, room, w, delta)


## Classroom movement stays in the presentation adapter; rules retain occupancy and door ownership.
func _show_classmates(mates: ClassmatesModule, room: Variant, me: Vector2, dt: float) -> void:
	var world := _campus_world()
	if world == null or room == null or not ClassmatesModule.eligible(room):
		if is_instance_valid(_mates_nodes): _mates_nodes.queue_free()
		_mates_nodes = null
		_mates_key = ""
		return
	var key := session.world_id
	if key != _mates_key or not is_instance_valid(_mates_nodes) or _mates_nodes.get_parent() != world:
		_mates_key = key
		if is_instance_valid(_mates_nodes): _mates_nodes.queue_free()
		_mates_nodes = ClassmatesView.new()
		world.add_child(_mates_nodes)
		var seats: Array = mates.layout(key)["seats"]
		if is_instance_valid(lan) and lan.playing() and key == "teach1":
			seats = seats.filter(func(t: Vector2i) -> bool: return t.y != 11 or t.x < 48 or t.x > 51)
		_mates_nodes.build(room,seats)
		_mates_nodes.room_sound.connect(func(cue: String, point: Vector3) -> void:
			if not opening_busy() and not _atmos_busy and audio.ambience and not story().over():
				audio.play(cue, {"pos": world.to_global(point), "world_pos": true, "unit": 2.2, "k": .34, "pitch": .86, "owner": "classroom"}))
	_mates_nodes.set_normal(exam_flow.normal_classroom() or (fake_normal()!=null and fake_normal().active()))
	if key == "teach1":
		_mates_nodes.show_name_card(school().name_card_seat(), session.character_id, school().seat_card)
	var bell: bool = broadcast() != null and broadcast().b["phase"] == "bell"
	var stare: bool = anomaly() != null and anomaly().an.get("active",false) and anomaly().an.get("id") == "stare"
	_mates_nodes.advance(dt,me,school().viol,mates.state.get("door"),stare,bell,patrol().nav if patrol()!=null else null)
	if bell: return
	# A3 is a separate brief glance in a quiet classroom; departure takes precedence.
	var mood := atmos()
	var turn := 0.0
	var turning := ""
	if mood != null and not mood.stare.is_empty() and mood.stare["room"] == key:
		var tt := float(mood.stare["t"])
		var tm: float = AtmosModule.CFG["stare_turn"]
		var th: float = AtmosModule.CFG["stare_hold"]
		var kk := tt/tm if tt<tm else (1.0 if tt<tm+th else maxf(0,1-(tt-tm-th)/tm))
		turn = kk*kk*(3-2*kk)
		turning = String(mood.stare["cls"])
	var rules := school()
	var groups := _mates_nodes.students_by_class
	if groups.has(turning) and rules.viol < 35 and not stare:
		var player_pos := CampusGeometry.to_scene(room, me)
		for student: Node3D in groups[turning]:
			var want := atan2(student.position.x - player_pos.x, student.position.z - player_pos.y)
			student.rotation.y = PI/2 + wrapf(want - PI/2, -PI, PI) * turn * .85
	for cls: String in groups:
		var gone := int(mood.seats.get("%d:%s" % [rules.day, cls], 0)) if mood != null and not _atmos_busy and rules.viol < 35 else 0
		_mates_nodes.show_absence(cls, gone)


# ---- chalk marks and the last life (game/features/campus/marks_module.gd) ----

var _marks_nodes: Node3D
var _marks_key := ""


func _read_side(name: String) -> Variant:
	var path := saves.side_path(name)
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			return parsed
	return null


func _write_side(name: String, data: Variant) -> void:
	var path := saves.side_path(name)
	if data == null:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data))
		file.close()


func _marks_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var solid := func(q: Vector2) -> bool:
		if maze_flow.here():
			var scene := CampusGeometry.to_scene(room, q)
			return maze().geometry.depth_at(scene.x, scene.y, 0.00001, float(p[1])) > 0.0
		if room != null:
			return CampusGeometry.SOLID_CH.contains(CampusGeometry.tile_at(room, q))
		return not _can_stand(q, null, 0.0)
	var floor_at := func(q: Vector2) -> Variant:
		if not maze_flow.here():
			return float(p[1])
		var scene := CampusGeometry.to_scene(room, q)
		var height := maze().geometry.ground_at(scene.x, scene.y, float(p[1]) + 0.42)
		return height if is_finite(height) and height >= float(p[1]) - 1.5 else null
	return {"scene": session.world_id, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])), "pitch": float(pose["pitch"]),
		"solid": solid, "floor": float(p[1]), "eye": player.camera.position.y, "floor_at": floor_at, "has_chalk": items() != null and items().has("chalk")}


func _apply_marks_events() -> void:
	var mk := marks()
	if mk == null:
		return
	for e: Dictionary in mk.take_events():
		match e["kind"]:
			"record":
				_record(e)
			"notice", "toast":
				ui.show_notice(String(e["text"]))
			"save":
				save_game()
			"changed":
				_marks_key = ""
			"fact":
				_play_hand_action("chalk", "chalk", {"mark": mk.marks.back()})
				fact({"kind": "chalk", "sym": e["sym"]})
				audio.play("foley.chalk")
			"choice":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var m := marks()
					if m != null and mine == _choice_count:
						m.choose(index)
						_apply_marks_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"])


## Chalk marks of this scene (and last run's ×) as flat labels on the wall or the floor.
func _show_marks() -> void:
	var mk := marks()
	var world := _campus_world()
	if mk == null or world == null:
		return
	var key := "%s:%d:%d" % [session.world_id, mk.serial, mk.marks.size()]
	if key == _marks_key and is_instance_valid(_marks_nodes) and _marks_nodes.get_parent() == world:
		return
	_marks_key = key
	if is_instance_valid(_marks_nodes):
		_marks_nodes.queue_free()
	_marks_nodes = Node3D.new()
	_marks_nodes.name = "ChalkMarks"
	world.add_child(_marks_nodes)
	var room: Variant = campus().room(session.world_id)
	var list: Array = mk.visible(session.world_id).duplicate()
	if maze_flow.here():
		list.append_array(maze_flow.chalk_presets())
	if mk.last_life is Dictionary and String(mk.last_life.get("scene", "")) == session.world_id:
		list.append({"x": mk.last_life["x"], "y": mk.last_life["y"], "h": 0.0, "face": "floor", "a": 0.0, "text": "× " + SchoolClock.fmt_clock(float(mk.last_life.get("tsec", 700))), "old": true})
	for m: Dictionary in list:
		var sp := CampusGeometry.to_scene(room, Vector2(float(m["x"]), float(m["y"])))
		if not m.has("text") and ChalkTexture.SYMBOLS.has(String(m.get("s", ""))):
			# The hand-drawn chalk picture (game/presentation/world/campus/chalk_texture.gd), lit by the scene.
			var sym := String(m["s"])
			var old := bool(m.get("old", false))
			var jj := fposmod(sin(float(absi(int(m.get("n", 0))) * 3 + 1) * 12.9898 + float(sym.length() * 7) * 78.233) * 43758.5453, 1.0)
			var quad := MeshInstance3D.new()
			var qm := QuadMesh.new()
			quad.mesh = qm
			var mat := StandardMaterial3D.new()
			mat.albedo_texture = ChalkTexture.texture(sym)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(0.84, 0.8, 0.71, 0.5) if old else Color(1, 1, 1, 0.92)
			mat.roughness = 1.0
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.render_priority = 2
			RenderMaterials.set_override(quad, mat)
			quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			quad.rotation_order = EULER_ORDER_YXZ
			if m["face"] == "floor":
				var sz := 0.8 * (0.92 + 0.16 * jj)
				qm.size = Vector2(sz, sz)
				quad.position = Vector3(sp.x, float(m["h"]) + 0.012, sp.y)
				quad.rotation = Vector3(-PI * 0.5, -float(m["a"]) - PI * 0.5 + (jj - 0.5) * 0.16, 0.0)
			else:
				var sw := 0.6 * (0.92 + 0.16 * jj)
				qm.size = Vector2(sw, sw)
				quad.position = Vector3(sp.x + cos(float(m["a"])) * 0.012, float(m["h"]) + float(m.get("f", 0.0)), sp.y + sin(float(m["a"])) * 0.012)
				quad.rotation = Vector3(0.0, -float(m["a"]) + PI * 0.5, (jj - 0.5) * 0.14)
			_marks_nodes.add_child(quad)
			continue
		var label := Label3D.new()
		label.text = String(m.get("text", MarksModule._sym(String(m.get("s", "x")))))
		label.font_size = 96
		label.pixel_size = 0.004
		label.modulate = Color(0.92, 0.91, 0.86, 0.55 if m.get("old", false) else 0.9)
		label.shaded = false
		label.double_sided = true
		if m["face"] == "floor":
			label.position = Vector3(sp.x, float(m["h"]) + 0.012, sp.y)
			label.rotation = Vector3(-PI * 0.5, -float(m["a"]) - PI * 0.5, 0.0)
		else:
			label.position = Vector3(sp.x, float(m["h"]) + float(m.get("f", 0.0)), sp.y)
			label.rotation.y = -float(m["a"]) + PI * 0.5
		_marks_nodes.add_child(label)


# ---- paper planes (game/features/story/paper_plane_module.gd) ----

var _plane_nodes: PaperPlaneView
var _plane_input_owned := false
var _plane_was_flying := false
var _plane_blocked_keys: Dictionary = {}


func _paper_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var weird := anomaly()
	return {"scene": session.world_id, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])), "now": session.clock.active_seconds,
		"reaction_window_mul": wuda_kid().reaction_window_mul(), "dead": story().dead, "can_stand": _can_stand.bind(room, float(p[1])),
		"busy": (weird != null and weird.is_active()) or phone_open() or ui.choice_open() or ui.bag_open() or ui.terminal_open() or player.hiding or school().seated or school().inspection_pending() or school().inspection_upcoming()
			or (patrol() != null and patrol().local_chase()) or (gaze() != null and not gaze().current().is_empty()),
		"steer": _paper_steer()}


func _paper_step(delta: float) -> void:
	var plane := paper()
	if plane == null:
		return
	plane.set_context(_paper_context())
	plane.tick(delta)
	_apply_paper_events()
	_show_plane(plane)


func _paper_owns_input() -> bool:
	var plane := paper()
	return plane!=null and plane.s["ev"]!=null and session.world_id==plane.s["ev"]["room"] and plane.phase() in ["read","flight"] and not story().over()


func _set_paper_input(owned: bool) -> void:
	if owned:
		player.enabled = false
		if not _plane_input_owned: player.clear_input()
	elif _plane_input_owned:
		player.clear_input()
		if session!=null and session.running and not get_tree().paused and not story().over() and not ui.choice_open() and not ui.bag_open() and not ui.terminal_open() and not phone_open() and not knife_flow.captured():
			player.enabled = true
	_plane_input_owned = owned


func _paper_steer() -> Dictionary:
	var result := ui.paper_directions()
	for key: String in ["l","r","u","d"]:
		var action: String = {"l":"move_left","r":"move_right","u":"move_forward","d":"move_back"}[key]
		var strength := Input.get_action_strength(action)
		if strength<=0: _plane_blocked_keys.erase(key)
		result[key] = minf(1,float(result.get(key,0))+(0.0 if _plane_blocked_keys.has(key) else strength))
	return result


func _clear_plane() -> void:
	if is_instance_valid(_plane_nodes):
		_plane_nodes.cancel_camera()
		_plane_nodes.queue_free()
	_plane_nodes = null
	_plane_was_flying = false
	_plane_blocked_keys.clear()
	ui.set_paper_flight(false)
	_set_paper_input(false)


func _show_plane(plane: PaperPlaneModule) -> void:
	var e: Variant = plane.s["ev"]
	var here: bool = e!=null and session.world_id==String(e["room"]) and e["phase"]!="hunt" and not story().over()
	if not here:
		_clear_plane()
		return
	var world := _campus_world()
	var window := plane.window_of(e)
	if world==null or window.is_empty():
		_clear_plane()
		return
	if not is_instance_valid(_plane_nodes):
		_plane_nodes = PaperPlaneView.new()
		_plane_nodes.build()
		world.add_child(_plane_nodes)
	var flying: bool = e["phase"]=="flight"
	if flying and not _plane_was_flying:
		for key: String in ["l","r","u","d"]:
			var action: String = {"l":"move_left","r":"move_right","u":"move_forward","d":"move_back"}[key]
			if Input.is_action_pressed(action): _plane_blocked_keys[key] = true
	_plane_was_flying = flying
	ui.set_paper_flight(flying)
	_set_paper_input(_paper_owns_input())
	_plane_nodes.show_event(e,campus().room(session.world_id),window,player.camera,plane.remaining())
	if e["phase"] == "read" and ui.choice_open():
		ui.show_paper_time(plane.read_window() - float(e["t"]), plane.read_window())


func _apply_paper_events() -> void:
	var plane := paper()
	if plane == null:
		return
	for e: Dictionary in plane.take_events():
		match e["kind"]:
			"record":
				_record(e)
			"notice":
				ui.show_notice(String(e["text"]))
			"fact":
				fact({"kind": "paper", "what": e["what"], "clean": e.get("clean", false)})
			"give":
				plane.gave(_add_item(String(e["id"])))
				_apply_paper_events()
			"steps":
				ui.hide_choice()
				audio.play("dread.steps", {"k": 1.0})
			"read":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var pl := paper()
					if pl == null or mine != _choice_count:
						return
					pl.set_context(_paper_context())
					if index == 0:
						pl.fold()
					else:
						pl.fail("drop")
					_apply_paper_events()
					_show_plane(pl)
				_lock_document()
				ui.show_choice("纸上的字：\n" + String(e["text"]), ["折好投回（E）", "扔掉"], false)
				ui.show_paper_time(float(e["timeout"]), float(e["timeout"]))
			"kill":
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				return


# ---- the gaze behind a window (game/features/story/window_gaze_module.gd) ----

var _gaze_nodes: WindowGazeView


func _gaze_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var weird := anomaly()
	return {"scene": session.world_id, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])), "pitch": float(pose["pitch"]), "eye": 1.65,
		"now": session.clock.active_seconds, "san": school().san, "reaction_window_mul": wuda_kid().reaction_window_mul(), "drain_mul": _drain_mul(), "vital_drain_mul": school().vital_drain_mul(), "dead": story().dead,
		"busy": (weird != null and weird.is_active()) or player.hiding or school().inspection_pending() or school().inspection_upcoming() or (patrol() != null and patrol().local_chase())
			or (paper() != null and paper().calm(session.clock.active_seconds))}


func _gaze_step(delta: float) -> void:
	var g := gaze()
	if g == null:
		return
	g.set_context(_gaze_context())
	g.tick(delta)
	_show_gaze(g)
	_apply_gaze_events()


func _show_gaze(g: WindowGazeModule) -> void:
	var cur := g.current()
	if cur.is_empty():
		if is_instance_valid(_gaze_nodes):
			_gaze_nodes.queue_free()
		_gaze_nodes = null
		return
	var world := _campus_world()
	if world == null:
		return
	var room: Variant = campus().room(session.world_id)
	var win: Dictionary = cur["w"]
	var sp := CampusGeometry.to_scene(room, win["p"])
	var nz := float(win["nz"])
	var key := "%s:%s:%s" % [session.world_id,win["c"],win["r"]]
	if is_instance_valid(_gaze_nodes) and (_gaze_nodes.get_meta("window")!=key or _gaze_nodes.get_parent()!=world):
		_gaze_nodes.queue_free()
		_gaze_nodes = null
	if not is_instance_valid(_gaze_nodes):
		_gaze_nodes = WindowGazeView.new()
		_gaze_nodes.set_meta("window",key)
		_gaze_nodes.build(nz)
		world.add_child(_gaze_nodes)
	_gaze_nodes.position = Vector3(sp.x,0,sp.y)
	# The original uses the standing EYE height, independently of crouch/temporary camera offsets.
	_gaze_nodes.track(world.to_global(Vector3(player.position.x,CameraMotion.EYE,player.position.z)))


func _apply_gaze_events() -> void:
	var g := gaze()
	if g == null:
		return
	for e: Dictionary in g.take_events():
		match e["kind"]:
			"notice":
				ui.show_notice(String(e["text"]))
			"breath":
				var room: Variant = campus().room(session.world_id)
				var bp := CampusGeometry.to_scene(room, e["p"])
				audio.play("threat.breath", {"pos": Vector3(bp.x, 1.6, bp.y)})
				ui.show_notice("（窗后 · 呼吸声）")
			"fact":
				fact({"kind": "gaze", "what": e["what"]})
			"pull":
				var pose := player.capture_pose()
				var ang := CampusGeometry.ang_from_yaw(float(pose["yaw"])) + float(e["yaw"])
				pose["yaw"] = CampusGeometry.yaw_from_ang(ang)
				pose["pitch"] = clampf(float(pose["pitch"]) + float(e["pitch"]), -1.4, 1.4)
				player.place(pose)
			"san":
				school().change_san(float(e["amount"]), 0.0)
			"san_zero":
				school().san = 0.0
			"kill":
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				g.after_kill(story().dead)
				return


# ---- campus tales: the midnight canteen and the late mirror ----

func _tales_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	return {"scene": session.world_id, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])), "tsec": school().tsec,
		"pitch": pose["pitch"], "eye_y": player.scene_camera_transform().origin.y, "line_clear": _line_clear.bind(room),
		"reaction_window_mul": wuda_kid().reaction_window_mul(), "can_look": player.enabled and not phone_open() and not ui.choice_open(),
		"clock": school().game_clock(), "san": school().san, "tt": school().tt, "dead": story().dead, "day": school().day,
		"special": days().today(school().day, school().tsec) if days() != null else "none", "on_leave": school().on_leave(),
		"seed": phone().run_seed if phone() != null else ""}


func _tales_step(delta: float) -> void:
	var tale := tales()
	if tale == null:
		return
	tale.set_context(_tales_context())
	tale.tick(delta)
	_apply_tales_events()
	var cw := _campus_world()
	if cw != null:
		cw.show_checkup(tale.checkup_today() and session.world_id == TalesModule.CHECKUP["room"], tale.queue_on(), tale.chart_line())


func _apply_tales_events() -> void:
	var tale := tales()
	if tale == null:
		return
	for e: Dictionary in tale.take_events():
		match e["kind"]:
			"clue":
				if e.has("text"):
					_record({"id": e["id"], "text": e["text"], "kind": "线索", "source": String(e.get("source", ""))})
			"record":
				_record(e)
			"notice", "toast":
				ui.show_notice(String(e["text"]))
			"advance":
				school().advance_game_time(float(e["minutes"]))
			"san":
				school().change_san(float(e["amount"]), float(e.get("min", -INF)), float(e.get("max", 100.0)))
			"viol":
				school().add_violation(float(e["amount"]))
			"saved":
				save_game()
			"tt":
				school().change_assimilation(float(e["amount"]), float(e["cap"]))
			"hold":
				school().tt_hold_until = float(e["until"])
			"stamina":
				school().change_stamina(float(e["amount"]))
			"fact":
				fact({"kind": "midnightMeal", "n": int(e["n"])})
				save_game()
			"choice":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var t := tales()
					if t != null and mine == _choice_count:
						t.set_context(_tales_context())
						t.choose(index)
						_apply_tales_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"], false)
			"kill":
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				return


# ---- special days and desk lessons (game/features/school/day_module.gd) ----

func _lesson_context() -> Dictionary:
	var day_rules := school()
	var room: Variant = campus().room(session.world_id)
	var p: Array = player.capture_pose()["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var weird := anomaly()
	var ok: bool = day_rules.seated and day_rules.at_my_seat(session.world_id, w) and SchoolClock.need_where(day_rules.tsec) == "教室" \
		and not player.hiding and not (weird != null and weird.is_active()) and not (patrol() != null and patrol().local_chase()) \
		and not day_rules.inspection_pending() and not day_rules.inspection_upcoming() and not story().dead
	return {"available": ok, "day": day_rules.day, "tsec": day_rules.tsec, "room": session.world_id, "exam": day_rules.exam_now(),
		"quiet": day_rules.inspection_pending() or day_rules.inspection_upcoming()}


func _day_step(_delta: float) -> void:
	var dm := days()
	if dm == null:
		return
	dm.tick_day(school().day, school().tsec)
	if dm.waiting != null and not dm.wait_allowed(_lesson_context()):
		dm.waiting = null
	_apply_day_events()


func _lesson_press() -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.send("lesson")
		return
	if is_instance_valid(debug_flow) and debug_flow.blocks_simulation(): return
	var dm := days()
	if dm == null or ui.choice_open():
		return
	var inv := investigation()
	if inv != null:
		inv.set_context(_invest_context())
		if inv.open_desk():
			_apply_invest_events()
			return
	dm.press(_lesson_context())
	_apply_day_events()


## LESSON.fastForward: studying runs extra full simulation steps (6× in all), never a jump.
func _study_fast_forward(delta: float) -> void:
	var dm := days()
	for _i in 5:
		if dm == null or dm.waiting == null or story().over() or story().dead:
			return
		if not dm.wait_allowed(_lesson_context()):
			dm.waiting = null
			return
		session.advance(delta, router.current.advances_calendar)
		_campus_step(delta)


func _apply_day_events() -> void:
	var dm := days()
	if dm == null:
		return
	for e: Dictionary in dm.take_events():
		match e["kind"]:
			"record":
				_record(e)
			"notice":
				ui.show_notice(String(e["text"]))
			"san":
				school().change_san(float(e["amount"]), -INF, float(e.get("max", 100.0)))
			"save":
				save_game()
			"fact":
				if e["what"] == "specialDay":
					fact({"kind": "specialDay", "id": e["id"]})
				else:
					fact({"kind": "lesson", "task": e["task"], "correct": e["correct"]})
			"choice":
				_choice_count += 1
				var mine := _choice_count
				var menu := String(e["menu"])
				_choice_handler = func(index: int) -> void:
					var d := days()
					if d == null or mine != _choice_count:
						return
					if menu == "lesson":
						d.answer(index, _lesson_context())
					elif index == 0:
						d.start_wait(school().day, school().tsec, session.world_id)
					elif index == 1:
						_stand_up()
					_apply_day_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"], menu != "lesson")
				if e.has("timer"):
					_choice_left = float(e["timer"])


# ---- the exchange visit and 《外国语学生》 (game/features/story/exchange_module.gd) ----

var _visit_nodes: Node3D


func _exchange_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var nav := CampusData.patrol_nav()
	phone().set_context(_phone_context())
	return {"scene": session.world_id, "x": w.x, "y": w.y, "day": school().day, "tsec": school().tsec, "dead": story().dead,
		"exchange_exam": session.modules.get_module(&"school.exchange_assistance"), "quiz_phone": phone(), "can_peek": talent().has("tech"), "diff": story().diff,
		"busy": (anomaly() != null and anomaly().is_active()) or school().inspection_pending(),
		"los": func(a: Vector2, b: Vector2) -> bool: return nav.los(PatrolNav.point("out", a.x, a.y), PatrolNav.point("out", b.x, b.y))}


func _exchange_step(delta: float) -> void:
	var visit := exchange()
	if visit == null:
		return
	visit.set_context(_exchange_context())
	visit.tick(delta)
	_show_visit(visit)
	_apply_exchange_events()


func _show_visit(visit: ExchangeModule) -> void:
	var show := visit.visible() and session.world_id == "out"
	if not show:
		if is_instance_valid(_visit_nodes):
			_visit_nodes.queue_free()
		_visit_nodes = null
		return
	var world := _campus_world()
	if world == null:
		return
	if not is_instance_valid(_visit_nodes):
		_visit_nodes = Node3D.new()
		_visit_nodes.name = "ExchangeVisit"
		world.add_child(_visit_nodes)
		for i in 7:
			var coat := ["3a4a6a","7a5a3a","5a6a4a","8a6a6a"]
			var fig := FigureModel.make("person" if i<4 else "tall",Color(coat[i] if i<4 else "22262a"),false,
				(1.03 if i==0 else .97) if i<4 else 1.0,Color("101010" if i<4 else "0a0a0a"),true,false,null,true)
			_visit_nodes.add_child(fig)
		# The bilingual reception sign outside the north gate of the administration building (exchange-fx.js sign()).
		var sp := CampusGeometry.to_scene(null, visit.reception_point() + Vector2(30.0, 4.0))
		_visit_nodes.add_child(ExchangeSign.make(sp))
	var members := visit.member_poses()
	var search: Array = visit.s.get("search",[])
	for i in 7:
		var fig := _visit_nodes.get_child(i) as Node3D
		fig.visible = i<4 or (visit.s["phase"]=="escort" and i-4<search.size())
		if not fig.visible: continue
		var point: Vector2 = members[i]["p"] if i<4 else Vector2(search[i-4]["x"],search[i-4]["y"])
		var sp := CampusGeometry.to_scene(null,point)
		var next := Vector3(sp.x,0,sp.y)
		FigureGait.step(fig, fig.position.distance_to(next), get_physics_process_delta_time())
		fig.position = next
		fig.rotation.y = -PI*.5-float(members[i]["yaw"]) if i<4 else atan2(sp.x-player.position.x,sp.y-player.position.z)


func _apply_exchange_events() -> void:
	var visit := exchange()
	if visit == null:
		return
	for e: Dictionary in visit.take_events():
		match e["kind"]:
			"save": save_game(true)
			"notice":
				ui.show_notice(String(e["text"]))
			"san":
				school().change_san(float(e["amount"]), float(e.get("min", -INF)))
			"permit":
				school().leave_until = maxf(school().leave_until, float(e["until"]))
			"fact":
				var f: Dictionary = e.duplicate()
				f["kind"] = "exchange"
				fact(f)
			"choice":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var v := exchange()
					if v != null and mine == _choice_count:
						v.set_context(_exchange_context())
						v.choose(index)
						_apply_exchange_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"], not bool(e.get("locked", false)))
			"kill":
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				return
			"ending":
				_reach_ending(String(e["id"]))
				return


# ---- vaulting, injury and the clinic (features/body) ----

var _fall_back: Variant = null


func _body_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	return {"scene": session.world_id, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])), "seated": school().seated,
		"hiding": player.hiding, "stam": school().stam, "moving": player.moving, "locked": patrol() != null and bool(patrol().pat["locked"]),
		"anomaly": anomaly() != null and anomaly().is_active(), "day": school().day, "dead": story().dead,
		"space": player.enabled and Input.is_key_pressed(KEY_SPACE) and not ui.choice_open()}


func _update_player_view(delta: float) -> void:
	player.update_view(delta, body().eye_drop() + (inception().eye_drop() if inception_flow.here() else 0.0))


func _body_step(delta: float) -> void:
	var limbs := body()
	if limbs == null:
		return
	limbs.set_context(_body_context())
	limbs.tick(delta)
	if limbs.hold > 0.0:
		ui.show_search(limbs.hold / BodyModule.VAULT_HOLD)
	_update_player_view(delta)
	if limbs.fall != null:
		player.enabled = false
	school().apply_injury_cap(limbs.stamina_cap_drop())
	_apply_body_events()


func _apply_body_events() -> void:
	var limbs := body()
	if limbs == null:
		return
	for e: Dictionary in limbs.take_events():
		match e["kind"]:
			"hand_action": _play_hand_action(e.action, e.get("item", ""))
			"notice":
				ui.show_notice(String(e["text"]))
			"hurt_fx":
				ui.flash_hurt(0.5)
			"stamina":
				school().change_stamina(float(e["amount"]))
			"fact":
				if e["what"] == "landed":
					fact({"kind": "vault", "what": "landed"})
				elif e["what"] == "treated":
					fact({"kind": "treated"})
			"give":
				if _add_item(String(e["id"])):
					limbs.gave_medkit(String(e["day"]))
					_apply_body_events()
			"land":
				_land_outside(String(e["room"]), int(e["side"]), e["from"])
				player.enabled = true
			"choice":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var b := body()
					if b != null and mine == _choice_count and index == 0:
						b.set_context(_body_context())
						b.vault()
						_apply_body_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"], false)
			"kill":
				_fall_back = e.get("back")
				player.reset_view()
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				if not story().dead:
					player.enabled = true
				return


## landOutside: next to the bridge's own footprint outside, on the side the player went over.
func _land_outside(room_id: String, side: int, from := {}) -> void:
	var r: Variant = campus().room(room_id)
	if r == null: return
	var landing := CampusLandmarks.vault_landing(CampusData.layout("out"), CampusData.patrol_nav(), r, side, from)
	if landing.is_finite():
		travel("out", {"position": [landing.x, landing.y, landing.z], "yaw": player.capture_pose()["yaw"], "pitch": 0.0}, false)


# ---- the fake-normal day and the escape ideas ----

var _fake_people: Node3D
var _fake_people_room := ""
var _fake_people_random := RandomNumberGenerator.new()


func _fake_people_clear() -> void:
	if is_instance_valid(_fake_people):
		_fake_people.queue_free()
	_fake_people = null
	_fake_people_room = ""


## Familiar figures face the player on open tiles when the model finishes assimilation.
func _fake_people_step(fnm: FakeNormalModule, room: Variant) -> void:
	var on := fnm.active() and room != null
	if not on:
		if _fake_people != null:
			_fake_people_clear()
		return
	var world := _campus_world()
	if world == null or (is_instance_valid(_fake_people) and _fake_people_room == session.world_id and _fake_people.get_parent() == world):
		return
	_fake_people_clear()
	_fake_people_room = session.world_id
	_fake_people = Node3D.new()
	_fake_people.name = "FakeNormalPeople"
	world.add_child(_fake_people)
	var p: Array = player.capture_pose()["position"]
	var me := Vector2(float(p[0]), float(p[2]))
	var grid: Array = room["grid"]
	var made := 0
	var tries := 0
	while made < 4 and tries < 160:
		tries += 1
		var c := 1 + _fake_people_random.randi() % maxi(1, int(room["cols"]) - 2)
		var r := 1 + _fake_people_random.randi() % maxi(1, int(room["rows"]) - 2)
		var ch := String(grid[r]).substr(c, 1)
		if ch in ["#", "=", "O", "S", "L"]:
			continue
		var s := CampusGeometry.to_scene(room, Vector2(float(room["ox"]) + (c + 0.5) * float(room["tw"]), float(room["oy"]) + (r + 0.5) * float(room["th"])))
		var d := s.distance_to(me)
		if d < 2.2 or d > 7.5:
			continue
		var fig := FigureModel.make("person", Color("#41505c"), true)
		fig.position = Vector3(s.x, 0.0, s.y)
		fig.rotation.y = atan2(s.x - me.x, s.y - me.y)
		_fake_people.add_child(fig)
		made += 1


## story.js tryFaceRoute / tryTrashRoute from the ideas list.
func _route_hint(route: String) -> void:
	var r := routes()
	if r == null:
		return
	if route == "face":
		if not r.hacked:
			ui.show_notice("我：得先进实验楼三楼机房里那间锁着的网络中心，再去行政楼三楼改数据。")
		elif not r.data_synced:
			ui.show_notice("我：白名单还没改完。")
		else:
			var pose := player.capture_pose()
			var w := CampusGeometry.to_world(null, float(pose["position"][0]), float(pose["position"][2]))
			if session.world_id != "out" or r.gate_at(w) != "w":
				ui.show_notice("我：还得去西小门的闸机前。")
			else:
				r.use_gate("w", school().day, school().seat_card)
				_apply_route_events(r)
	elif route == "trash":
		if session.world_id != "trash1":
			ui.show_notice("我：得先进食堂后勤间。")
		else:
			r.use_trash("trash1", school().day)
			_apply_route_events(r)
	elif route == "beast":
		var room: Variant = campus().room(session.world_id)
		var p: Array = player.capture_pose()["position"]
		if session.world_id != "teach1" or not RoutesModule.in_stall(room,CampusGeometry.to_world(room,p[0],p[2])):
			ui.show_notice("我：得在教学楼一楼的厕所里，第三个隔间门口。")
		elif r.open_stall(session.world_id):
			facilities().spots["stall"] = true
			_apply_route_events(r)
		else:
			facilities()._stall(session.world_id)
			_apply_facility_events()


# ---- the phone, the network and 《网安仙人》 (features/phone) ----

func _phone_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var own: Dictionary = CampusData.campus().get("own_seat", {})
	var classroom := session.world_id == String(own.get("room", "")) and school().in_classroom_here(session.world_id, w)
	return {"held": items() != null and items().has("phone"), "tech": talent() != null and talent().has("tech"), "classroom": classroom, "scene": session.world_id, "x": w.x, "y": w.y, "dead": story().dead,
		"blackout": anomaly() != null and anomaly().blackout_now()}


func _phone_step(delta: float, game_minutes: float = 0.0) -> void:
	var net := phone()
	if net == null:
		return
	net.set_context(_phone_context())
	net.tick(delta, true, game_minutes)
	_phone_shell_step(delta)
	_snake_step(delta)
	if ui.terminal_open():
		if not net.terminal_open or Input.is_action_just_pressed("pause"):
			_terminal_closed()
		else:
			_paint_terminal()
	_apply_phone_events()


func _paint_terminal() -> void:
	var net := phone()
	ui.show_terminal("\n".join(PackedStringArray(net.puzzle["history"])), net.status_text())


func _terminal_command(line: String) -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.send("terminal", {"line": line})
		return
	var net := phone()
	if net == null:
		return
	net.set_context(_phone_context())
	net.run_line(line)
	_paint_terminal()
	_apply_phone_events()


func _terminal_closed() -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.close_terminal()
		return
	ui.hide_terminal()
	if phone() != null:
		phone().terminal_open = false
	if session != null and not story().over() and not story().dead:
		player.enabled = true
		_resume_mouse()


func _apply_phone_events() -> void:
	var net := phone()
	if net == null:
		return
	for e: Dictionary in net.take_events():
		match e["kind"]:
			"hand_action": _play_hand_action(e.action, e.get("item", ""), e.get("contact", {}))
			"record":
				_record(e)
			"warning":
				if not _dread_context().busy and dread().allow(1):
					net.warned_wave = e.wave
					dread().note("radio",1)
					audio.play("dread.radio",{"k":.4+float(e.stage)*.15})
					ui.show_notice(e.text)
			"sweep":
				if net.consume_warning(e.wave) and patrol()!=null and not _dread_context().busy:
					patrol().set_context(_patrol_context(campus().room(session.world_id),player.capture_pose()))
					patrol().reveal_wireless()
			"toast", "notice":
				ui.show_notice(String(e["text"]))
			"save":
				if not story().dead:
					save_game()
			"reveal":
				if patrol() != null:
					patrol().set_context(_patrol_context(campus().room(session.world_id), player.capture_pose()))
					patrol().reveal_wireless()
			"location":
				ui.show_notice("巡察查询：" + (patrol().location_label() if patrol() != null and bool(net.device["network"]) else "尚未接入学校网络"))
			"sync":
				if routes() != null:
					routes().sync("phone")
					_apply_route_events(routes())
			"rest_pc":
				if facilities() != null:
					facilities().set_context(_facility_context())
					facilities().rest("pc")
					_apply_facility_events()
			"terminal":
				_lock_document()
				_paint_terminal()
			"choice":
				_choice_count += 1
				var mine := _choice_count
				var menu := String(e["menu"])
				var cx := float(e.get("x", 0.0))
				var cy := float(e.get("y", 0.0))
				_choice_handler = func(index: int) -> void:
					var n := phone()
					if n == null or mine != _choice_count:
						return
					n.set_context(_phone_context())
					if menu == "phone":
						n.phone_choose(index)
					elif menu=="office":
						if index>=0: n.office_choose(campus().office,cx,cy,index)
					elif index==5:
						n.office_choose(campus().office,cx,cy)
					else:
						n.computer_choose(index, cx, cy)
					_apply_phone_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"])
			"ending":
				ui.hide_terminal()
				_reach_ending(String(e["id"]))
				return


# ---- the broadcast station and 《放学》 (game/features/story/broadcast_module.gd) ----

var _mic_open := false
var _mic_panel: MicPanel
var _mic_hold_button := false
var _radio_job: Variant = null   # {index, t, seconds, x, y, scene}
var _crowd_nodes: DepartingCrowd


func _broadcast_context() -> Dictionary:
	var ctx := _facility_context()
	var weird := anomaly()
	var scare := dread()
	ctx.merge({"dread_ok": scare != null and not bool(_dread_context()["busy"]) and scare.allow(1),
		"operation_duration_mul": wuda_kid().factor(-0.15),
		"day": school().day, "diff": story().diff, "dead": story().dead, "hiding": player.hiding, "night": SchoolClock.is_night(school().tsec),
		"anomaly_active": weird != null and weird.is_active(), "anomaly_id": weird.active_id() if weird != null else "",
		"inspection_pending": school().inspection_pending(), "inspection_quiet": school().inspection_pending(),
		"gate_n": CampusGeometry.gate_center(CampusData.campus(), "n"),
		"piano_closed": days() != null and days().closed("piano", school().day, school().tsec)}, true)
	return ctx


func _broadcast_step(delta: float) -> void:
	var radio := broadcast()
	if radio == null:
		return
	radio.set_context(_broadcast_context())
	if _mic_open:
		if not radio.near_station() or story().dead or Input.is_action_just_pressed("pause") or radio.b["phase"] == "bell":
			_close_mic()
		else:
			var want := _mic_hold_button or Input.is_key_pressed(KEY_SPACE) or Input.is_action_pressed("interact")
			if want and not radio.held:
				radio.hold(true)
			elif not want and radio.held:
				radio.hold(false)
			var why := radio.reason()
			var names: Array = radio.papers().map(func(id: String) -> Array: return [id, "%s · %s" % [items().item_name(id), "红笔／第 0 天" if id == "notice_fake" else "蓝黑墨水"]])
			var cur := String(radio.b["selected"])
			var st := "长铃已响，跟随同学从北门离校。" if radio.b["phase"] == "bell" else (why if why != "" else "已播完 %d/4 段 · %s" % [int(radio.b["completed"]), "正在播音，门禁已报告这个房间。" if radio.held else "从当前这一段开始，松开会重读。"])
			_mic_panel.paint(names, cur, radio.paper_text(cur) if radio.papers().has(cur) else "手里没有这一页", st, radio.progress, radio.reading_seconds(), radio.held, why == "" and not radio.papers().is_empty())
			ui.show_search(radio.progress / radio.reading_seconds() if radio.held else 0.0)
	if _radio_job != null:
		var j: Dictionary = _radio_job
		var here := Vector2(float(radio._c["x"]), float(radio._c["y"]))
		if session.world_id != String(j["scene"]) or here.distance_to(Vector2(float(j["x"]), float(j["y"]))) > 5.0:
			_radio_job = null
			ui.show_search(0.0)
			ui.show_notice("我：手一松，没翻完。")
		else:
			j["t"] = float(j["t"]) + delta
			ui.show_search(float(j["t"]) / float(j["seconds"]))
			if float(j["t"]) >= float(j["seconds"]):
				_radio_job = null
				ui.show_search(0.0)
				radio.job_done(int(j["index"]))
	radio.tick(delta)
	_show_crowd(radio)
	_apply_broadcast_events()


func _show_crowd(radio: BroadcastModule) -> void:
	var p := radio.crowd()
	var world := _campus_world()
	if p.is_empty() or session.world_id != "out" or world == null:
		if is_instance_valid(_crowd_nodes): _crowd_nodes.queue_free()
		_crowd_nodes = null
		return
	if not is_instance_valid(_crowd_nodes) or _crowd_nodes.get_parent() != world:
		if is_instance_valid(_crowd_nodes): _crowd_nodes.queue_free()
		_crowd_nodes = DepartingCrowd.new()
		world.add_child(_crowd_nodes)
	_crowd_nodes.update(p, Callable(), radio.crowd)


func _open_mic() -> void:
	var radio := broadcast()
	if radio == null:
		return
	if radio.papers().is_empty():
		ui.show_notice("我：手里没有通知稿。")
		return
	if _mic_panel == null:
		_mic_panel = MicPanel.new()
		_mic_panel.paper_selected.connect(func(id: String) -> void:
			if broadcast() != null:
				broadcast().select(id))
		_mic_panel.hold_changed.connect(func(on: bool) -> void: _mic_hold_button = on)
		_mic_panel.closed.connect(_close_mic)
		ui.get_node("Root").add_child(_mic_panel)
	if not radio.papers().has(String(radio.b["selected"])):
		radio.b["selected"] = radio.papers()[0]
	_mic_open = true
	_mic_hold_button = false
	player.enabled = false
	player.clear_input()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_mic_panel.visible = true


func _close_mic() -> void:
	var was := _mic_open
	_mic_open = false
	_mic_hold_button = false
	if _mic_panel != null:
		_mic_panel.cancel_hold()
		_mic_panel.visible = false
	if broadcast() != null:
		broadcast().hold(false)
	ui.show_search(0.0)
	if was and session != null and session.running and not get_tree().paused and not story().dead and not ui.choice_open():
		player.enabled = true
		_resume_mouse()


func _apply_broadcast_events() -> void:
	var radio := broadcast()
	if radio == null:
		return
	for e: Dictionary in radio.take_events():
		match e["kind"]:
			"dread_note":
				if dread() != null:
					dread().note(String(e["what"]), 1)
			"record":
				_record(e)
			"notice", "toast":
				ui.show_notice(String(e["text"]))
			"san":
				school().change_san(float(e["amount"]), float(e.get("min", -INF)))
			"save":
				if not story().dead:
					save_game(true)
			"fact":
				fact({"kind": "broadcast", "what": e["what"], "real": e.get("real", true)})
			"job":
				var w := Vector2(float(radio._c["x"]), float(radio._c["y"]))
				_radio_job = {"index": int(e["index"]), "t": 0.0, "seconds": float(e["seconds"]), "x": w.x, "y": w.y, "scene": session.world_id}
			"guard":
				if facilities() != null:
					facilities().set_context(_facility_context())
					facilities()._guard()
					_apply_facility_events()
			"note":
				audio.play("music.piano", {"pitch": [1.0, 1.0, 1.12, 1.26, 1.0, 0.75][int(e["note"])]})
			"radio":
				audio.play("dread.radio", {"pitch": 1.0 if bool(e["real"]) else 0.87})
			"bell_start":
				_close_mic()
				audio.loop("dismissal", true, -10.0)
			"bell_stop":
				audio.loop("dismissal", false)
			"mic":
				_open_mic()
			"choice":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var r := broadcast()
					if r != null and mine == _choice_count:
						r.set_context(_broadcast_context())
						r.choose(index)
						_apply_broadcast_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"])
			"kill":
				_close_mic()
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				return
			"ending":
				audio.loop("dismissal", false)
				_reach_ending(String(e["id"]))
				return


# ---- the garage and the drive (features/garage) ----

func _garage_context() -> Dictionary:
	var room: Variant = campus().room(session.world_id)
	var pose := player.capture_pose()
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var weird := anomaly()
	var bag := items()
	return {"scene": session.world_id, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])),
		"pitch": pose["pitch"], "eye_y": player.scene_camera_transform().origin.y, "san": school().san, "run": player.sprinting,
		"operation_duration_mul": wuda_kid().factor(-0.15), "diff": story().diff,
		"torch": bag != null and bag.torch_on, "has_key": bag != null and bag.has("key"), "hotwire": talent() != null and talent().has("drive"), "dead": story().dead, "enter_cool": _enter_cool,
		"busy": (weird != null and weird.is_active()) or (school() != null and school().inspection_pending()),
		"can_stand": _can_stand.bind(room, float(p[1])), "drain_mul": _drain_mul()}


func _garage_step(delta: float, room: Variant, pose: Dictionary) -> void:
	var cars := garage()
	if cars == null:
		return
	_enter_cool = maxf(0.0, _enter_cool - delta)
	cars.set_context(_garage_context())
	cars.tick(delta)
	if cars.job != null:
		ui.show_search(cars.job_progress())
	var world := _campus_world()
	if world != null:
		var shown := session.world_id == GarageModule.ROOM and cars.roam_visible()
		var at := Vector2.ZERO
		if shown:
			at = CampusGeometry.to_scene(room, Vector2(float(cars.roam["x"]), float(cars.roam["y"])))
		world.show_garage_shadow(shown, at, float(pose["position"][1]),
				delta, story().diff == "hard", school().san, settings.get_int("reduce_flash") == 1)
		_present_car_highlight(world)
	_apply_garage_events()


func _present_car_highlight(world: CampusWorld, senses_enabled: bool = true) -> void:
	if world.scene_id != GarageModule.ROOM:
		return
	var cars := garage()
	var highlight := senses_enabled and cars != null and not cars.car_used and talent() != null and talent().has("drive")
	world.show_car_candidates(cars.candidate_cells() if highlight else PackedStringArray())


func _clear_talent_view() -> void:
	ui.show_patrol_radar()
	var world := _campus_world()
	if world != null and world.lighting != null and world.lighting.night_vision:
		_update_campus_lighting(world, 0.0, false)
	else:
		ui.scene_post().parameter("night_vision", 0.0)
	if world != null:
		world.show_correct_car("")
		world.set_patrol_sensed(false)


func _apply_garage_events() -> void:
	var cars := garage()
	if cars == null:
		return
	for e: Dictionary in cars.take_events():
		match e["kind"]:
			"road_cost", "san":
				var amount := -float(e.amount) if e.kind == "road_cost" else float(e.amount)
				school().change_san(amount, float(e.get("min", 0.0)))
				if school().san <= 0 and _drive_view != null:
					kill("我认不出路，也想不起握着方向盘的是谁。", "vignette", "san")
					return
			"drive_incident": _drive_incident(String(e["incident"]))
			"hand_action": _play_hand_action(e.action, e.get("item", ""))
			"record":
				_record(e)
			"notice", "toast":
				ui.show_notice(String(e["text"]))
			"step":
				var room: Variant = campus().room(session.world_id)
				var s := CampusGeometry.to_scene(room, Vector2(float(e["x"]), float(e["y"])))
				audio.step_on("garage", 1.1, {"pos": Vector3(s.x, float(player.capture_pose()["position"][1]) + 0.2, s.y)})
			"fact":
				fact({"kind": "garage", "what": e["what"], "tried": int(e.get("tried", 0))})
			"save":
				save_game()
			"choice":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var g := garage()
					if g != null and mine == _choice_count:
						g.set_context(_garage_context())
						g.choose(index)
						_apply_garage_events()
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"])
			"drive":
				_play_car_intro()
			"kill":
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				return
			"ending":
				_leave_drive()
				_reach_ending(String(e["id"]))
				return


## CarChase.start: out on the road north of the north gate, the campus hidden behind the drive.
## The opening of the drive (cutscene.js car): headlights in the garage, then the gate seen from outside; then the real drive.
func _play_car_intro() -> void:
	if session == null: return
	var world := _campus_world()
	if world == null or DisplayServer.get_name() == "headless":
		_enter_drive(true)
		return
	if _ending_cut != null and is_instance_valid(_ending_cut):
		_ending_cut.queue_free()
	_ending_cut = EndingCut.new()
	_ending_cut.name = "CarIntro"
	add_child(_ending_cut)
	var was_paused := get_tree().paused
	player.enabled = false
	get_tree().paused = true
	_ending_cut.finished.connect(func(_skipped: bool) -> void:
		if _skipped and playtest.recording: playtest.horror.skip()
		get_tree().paused = was_paused
		_enter_drive(true))
	_ending_cut.audio = audio
	var gate := EndingCut.gate_scene(CampusData.campus(), "n")
	var switch_out := func() -> Node3D:
		# Out of the garage and through the north gate: the real outdoors, in front of the gate (cutscene.js car, beginOutsideStage).
		travel("out", {"position": [gate.x, 0.05, gate.z - 4.0], "yaw": 0.0, "pitch": 0.0}, false)
		return _campus_world()
	_ending_cut.begin("car", world, CampusData.campus(), player, ui, Callable(), {"switch": switch_out, "tsec": school().tsec if school() != null else 0.0})


func _enter_drive(tune_radio: bool = false) -> void:
	var at := CampusGeometry.to_scene(null, CampusGeometry.gate_center(CampusData.campus(), "n") + Vector2(0, 80))
	# Older chase saves stored the player body on the detached road at Y=400.
	if session.world_id != "out" or player.position.y > 100.0:
		travel("out", {"position": [at.x, 0.05, at.y], "yaw": CampusGeometry.yaw_from_ang(-PI * 0.5), "pitch": 0.0}, false)
	_show_drive(true)
	if tune_radio: _tune_car_radio()


func _tune_car_radio() -> void:
	if not is_instance_valid(_drive_view) or not _at_wheel: return
	_attach_hands()
	_hands.set_driving(true, _drive_axis().x)
	_play_hand_action("radio")
	audio.play("dread.radio", {"k": .27, "owner": "car_radio"})


func _show_drive(driver: bool) -> void:
	_at_wheel = driver
	ui.set_drive_controls("driver" if driver else "passenger")
	if _drive_view != null: return
	_clear_talent_view()
	_drive_view = CarChaseView.new()
	if garage().chase is Dictionary: _drive_view.initial_road = garage().chase.get("route", {})
	_drive_view.name = "CarChaseView"
	_drive_view.position = CarChaseView.STAGE_ORIGIN
	add_child(_drive_view)
	var world := _campus_world()
	if world != null:
		world.visible = false
	player.enabled = false
	player.clear_input()
	ui.show_prompt("")
	ui.set_lift_close(false)
	_drive_view.shake_enabled = player.view_motion.shake_enabled
	_drive_view.shake_strength = player.view_motion.shake_strength
	_drive_view.camera.make_current()
	audio.play("scene.engine", {"owner": "car_engine", "loop": true, "pitch": .68})


func _leave_drive() -> void:
	_at_wheel = false
	ui.set_drive_controls("")
	ui.show_drive_incident("", false)
	if _drive_view != null:
		if is_instance_valid(_hands) and _hands.get_parent() == _drive_view.camera:
			_hands.reparent(player.camera, false)
			_hands.set_driving(false, 0.0)
			_hands.cancel_action()
		player.camera.make_current()
		_drive_view.queue_free()
		_drive_view = null
	var world := _campus_world()
	if world != null:
		world.visible = true
	if audio != null:
		audio.stop_owned("car_radio")
		audio.stop_owned("car_engine")
		audio.drive_pursuit(0.0, 0.0, 0.0)


func driving() -> bool:
	return _drive_view != null and garage() != null and garage().driving()


func _drive_step(delta: float) -> void:
	var cars := garage()
	if get_tree().paused or delta <= 0 or story().dead: return
	cars.set_context(_garage_context())
	phone().navigation_tick(delta, items().has("phone"))
	cars.chase_step(delta, _drive_input())
	_apply_garage_events()
	if cars.chase != null and not story().dead:
		var d: Dictionary = cars.chase
		_present_drive(d)
		ui.show_death_scene("vignette", 0.48 * (1.0 - smoothstep(2.8, 22.0, CarChaseRules.shadow_gap(d))))


func _drive_input() -> Dictionary:
	return CarChaseRules.controls(_drive_axis())


func _drive_axis() -> Vector2:
	if player.editing_text() or ui._mode != "play": return Vector2.ZERO
	var touch := ui.drive_touch()
	return Vector2(clampf(Input.get_axis("move_left", "move_right") + touch.x, -1, 1),
		clampf(Input.get_axis("move_forward", "move_back") + touch.y, -1, 1))


func _reply_drive() -> void:
	if not driving() or not _at_wheel or ui._mode != "play": return
	var incident: Dictionary = garage().chase.get("incidents", {}).get("active", {})
	if incident.get("kind") != "rear_breath": return
	if lan.playing():
		lan.send("drive_reply", {"incident_id": int(incident["id"])})
	elif garage().reply_drive(int(incident["id"])):
		_apply_garage_events()


func _drive_incident(kind: String) -> void:
	if not is_instance_valid(_drive_view): return
	if settings.get_int("horror_audio") != 0:
		match kind:
			"windscreen": audio.play("world.creak", {"k": .42})
			"road_repeat": audio.play("dread.radio", {"k": .24, "owner":"car_radio"})
			"rear_tap": audio.play("dread.knock", {"k": .48, "pan": -.36})
			"rear_breath", "reply_missed": audio.play("threat.breath", {"k": .46, "pan": .48})
			"bump_contact": audio.play("step.garage", {"k": .40})
	_drive_view.incident_impact(kind)


func _present_drive(chase: Dictionary, role: String = "") -> void:
	_drive_view.horror_enabled = settings.get_int("horror_visual") != 0
	_drive_view.update(chase)
	_drive_view.focus_sanity(school().san, settings.get_int("distortion"), settings.get_int("reduce_flash") == 1)
	var incident: Dictionary = chase.get("incidents", {}).get("active", {})
	var reply: bool = incident.get("kind") == "rear_breath"
	var prompt := "后座有人。等待驾驶员应答。" if reply and not _at_wheel else DrivingIncidents.prompt(incident, chase)
	if prompt.is_empty(): prompt = RoadItinerary.guidance(chase, phone().navigating(items().has("phone")))
	ui.show_drive_incident(prompt, _at_wheel and reply)
	ui.show_pressure(school().san, false)
	ui.show_status("校外高速" + role, "%d km/h · 车况 %d/3 · %d%%" % [roundi(float(chase["speed"]) * 3.6), int(chase["hp"]), roundi(float(chase["distance"]) / CarChaseRules.length_m(chase) * 100.0)], "warn" if CarChaseRules.shadow_gap(chase) < 16.0 else "", "")


func _open_admin_form() -> void:
	var form := session.modules.get_module(&"school.admin_form") as AdminForm
	if form.day == school().day and form.phase == "graded" and form.score >= AdminForm.PASS:
		routes().use_data("admin3")
		_apply_route_events(routes())
		return
	if not form.begin(school().day, phone().run_seed):
		ui.show_notice("今天两次录入都没通过。")
		return
	var card := form.card()
	_choice_handler = func(option: int) -> void:
		if option < 0: return
		match form.select(option):
			"passed":
				routes().use_data("admin3")
				_apply_route_events(routes())
			"failed":
				school().change_san(-5.0, 0.0)
				ui.show_notice("未通过录入。理智 −5。" + ("还可以补考一次。" if form.attempts < 2 else ""))
			_:
				_open_admin_form.call_deferred()
		save_game(true)
	_lock_document()
	ui.show_choice(card["text"], card["labels"])


## Escape routes: delayed lines, terminals, gates, the face quiz and endings.
func _office_day(knock: bool) -> void:
	var line := campus().office_day(school().day,phone().run_seed,knock)
	if not line.is_empty():
		audio.play("dread.radio" if campus().office.open else "ui.click")
		ui.show_notice(line)
	save_game(true)


func _routes_step(delta: float) -> void:
	if campus().office.total>=3 and not campus().office.open and campus().office.day < school().day:
		_office_day(false)
	var route := routes()
	if route == null:
		return
	route.tick(delta)
	_apply_route_events(route)
	if _dead() or school().seat_card.clearance != 1: return
	var at := CampusGeometry.to_world(null, player.position.x, player.position.z)
	var back := route.step_paper_trial(school().seat_card, session.world_id, at)
	if not back.is_empty():
		player.restore_pose(back)
		_sync_world()
		_hint_cooldown = 0.0
		_apply_route_events(route)


func _apply_route_events(route: RoutesModule, hand_contact: Dictionary = {}) -> void:
	for e: Dictionary in route.take_events():
		match e["kind"]:
			"hand_action": _play_hand_action(e.action, e.get("item", ""), (e.get("contact", {}) as Dictionary).merged(hand_contact))
			"access_code":
				_close_phone()
				_choice_handler = func(index: int) -> void:
					if index != 0 or route != routes() or _dead(): return
					if e.channel == "terminal" and session.world_id != "admin3": return
					if e.channel == "phone":
						phone().set_context(_phone_context())
						if not phone().available() or not phone().device.network: return
					route.sync(e.channel,ui.access_digits)
					_apply_route_events(route)
				_lock_document()
				ui.show_keypad(e.text)
			"gate_chime":
				var world := _campus_world()
				if world != null: world.show_west_trial(school().seat_card.trial_stage())
				audio.play("ui.beep")
			"save":
				save_game(true)
			"fact_face":
				fact({"kind": "face", "correct": bool(e["correct"])})
			"record":
				_record(e)
			"notice":
				ui.show_notice(String(e["text"]))
			"toast":
				ui.show_notice(String(e["text"]))
			"san":
				school().change_san(float(e["amount"]), float(e.get("min", -INF)))
			"choice", "paper_gate":
				_choice_count += 1
				var mine := _choice_count
				_choice_handler = func(index: int) -> void:
					var r := routes()
					if r != null and mine == _choice_count:
						if e["kind"] == "paper_gate":
							var at := CampusGeometry.to_world(null, player.position.x, player.position.z)
							r.return_paper(school().seat_card, e, index, session.world_id, at)
						else:
							r.choose(index, story().diff if story() != null else "easy")
						_apply_route_events(r)
				_lock_document()
				ui.show_choice(String(e["text"]), e["labels"])
			"kill":
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				return
			"ending":
				_reach_ending(String(e["id"]))
				return


func _show_false_normal() -> void:
	fake_normal().showing = true
	ui.set_normal_world(1)
	var world := _campus_world()
	if world != null and world.lighting != null:
		world.lighting.world_normal = 1
		world.lighting.update(0, 720, player.camera)
	if is_instance_valid(_mates_nodes): _mates_nodes.set_normal(true)
	_fake_people_step(fake_normal(), campus().room(session.world_id))


## story.js triggerEnding: the run is over; the save is cleared; the ending is recorded.
func _reach_ending(id: String) -> void:
	if id == "false_normal" and (school() == null or school().tt < 100): return
	var fate := story()
	var card := fate.trigger_ending(id, school().seat_card, investigation().paper_sample() if investigation() != null else "") if fate != null else {}
	if card.is_empty():
		return
	_reset_sensory()
	_clear_talent_view()
	var fake := bool(card.get("fake",false))
	var terminal_false := id == "false_normal"
	_clear_plane()
	player.enabled = false
	player.clear_input()
	audio.stop_all()
	var memory: String = card["memory"]
	audio.play("ui.achieve.epic")
	ui.hide_choice()
	ui.hide_bag()
	if items() != null: items().cancel_search()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var run_line := ""
	if fake and not terminal_false:
		pass # The confiscated-knife interlude resumes this run.
	elif speedrun.run.is_empty():
		saves.clear()
		ui.set_save_available(saves.exists())
	else:
		var rec_e := _read_speedrun()
		run_line = _speedrun_result(speedrun.fail("failed", rec_e) if terminal_false else speedrun.finish(memory, rec_e), rec_e)
		ui.speedrun_text = ""
	_record_ending(id)
	if achievements() != null and routes() != null:
		achievements().face_wrong = maxi(0, routes().wrong_answers())
	if not fake: _write_side("last_life.json", null)
	fact({"kind": "ending", "id": id, "fake":fake, "legit":not fake, "day": school().day, "diff": story().diff, "talent": talent().id if talent() != null else "none"})
	_last_result = {} if fake else _score_ending(id, String(card["title"]))
	var meta := "第 %d 天" % school().day
	if items() != null and items().has_clock():
		meta += " · " + SchoolClock.fmt_clock(school().tsec)
	if run_line != "":
		meta += "\n" + run_line
	var ending_session := session
	var show_card := func() -> void:
		if session != ending_session:
			return
		ui.show_ending(String(card["title"]), String(card["tag"]), card["lines"], meta, achievements().run_new_labels() if achievements() != null else PackedStringArray(),
			"rated" if bool(_last_result.get("rated", false)) else ("debug" if bool(_last_result.get("debug", false)) else ""), memory, card.evidence)
		ui.set_ending_wake(fake and not terminal_false)
	if id in ["dismissal","cyber","international","car"] and session != null and session.world_id != "out" and DisplayServer.get_name() != "headless":
		# The last stage of the dismissal is the real campus at the north gate: take the player outside first, then play (Engine.beginOutsideStage).
		var gate := EndingCut.gate_scene(CampusData.campus(), "n")
		travel("out", {"position": [gate.x, 0.05, gate.z - 4.0], "yaw": 0.0, "pitch": 0.0}, false)
		await get_tree().process_frame
		await get_tree().process_frame
		if session != ending_session:
			return
	var cut := "car_tail" if id == "car" else id
	if not card.evidence.get("sample", "").is_empty() and EndingCut.needs_outdoor(id) and session.world_id != "out":
		cut = EndingCut.PAPER_REVIEW
	if _play_ending_cut(cut, card.evidence, show_card): return
	if terminal_false: _show_false_normal()
	show_card.call()


func _record_ending(id: String) -> void:
	var evidence_id := "ending:" + id
	if Recollection.PIECES.has(evidence_id):
		var epilogue := RoutesModule.card(id)
		remember(evidence_id, " ".join(epilogue["lines"]), epilogue["title"], school().day)
	var path := saves.side_path("ends.json")
	var seen_ends: Dictionary = {}
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			seen_ends = parsed
	var fresh_record := not bool(seen_ends.get(id,false))
	if id == "face": seen_ends["faceElectronic"] = 1
	seen_ends[id] = 1
	if fresh_record and archive_flow.rules.mark_first_cut("end:"+id,int(Time.get_unix_time_from_system()*1000)):
		archive_flow.store.write(archive_flow.rules)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(seen_ends))
		file.close()

func _play_ending_cut(id: String, evidence: Dictionary, show_card: Callable) -> bool:
	var world := router.world_instance()
	if world == null or session == null or DisplayServer.get_name() == "headless": return false
	if id != EndingCut.PAPER_REVIEW and (not EndingCut.has(id) or (EndingCut.needs_outdoor(id) and session.world_id != "out")): return false
	_cancel_dream_wake()
	if is_instance_valid(_ending_cut):
		_ending_cut.cancel()
		_ending_cut.queue_free()
	_ending_cut = EndingCut.new()
	_ending_cut.name = "EndingCut"
	add_child(_ending_cut)
	var was_paused := get_tree().paused
	var pauses_world := not lan.playing()
	if pauses_world: get_tree().paused = true
	_ending_cut.finished.connect(func(skipped: bool) -> void:
		if skipped and playtest.recording: playtest.horror.skip()
		if pauses_world: get_tree().paused = was_paused
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		show_card.call())
	_ending_cut.audio = audio
	_ending_cut.begin(id, world, CampusData.campus(), player, ui, Callable(), {
		"card_backdrop":true, "reduce_flash":settings.get_int("reduce_flash") == 1,
		"how": String(exchange().s.get("how", "exam")) if exchange() != null else "exam",
		"tsec": school().tsec, "character": session.character_id, "evidence": evidence})
	return true


func _anomaly_context(room: Variant, pose: Dictionary) -> Dictionary:
	var p: Array = pose["position"]
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var day_rules := school()
	var bag := items()
	var watcher := patrol()
	var item_names := {}
	if bag != null:
		for id: String in bag.bag:
			item_names[id] = bag.item_name(id)
	var tile := ""
	if room != null:
		tile = CampusGeometry.tile_at(room, w)
	return {"scene": session.world_id, "x": w.x, "y": w.y, "ang": CampusGeometry.ang_from_yaw(float(pose["yaw"])), "tsec": day_rules.tsec, "day": day_rules.day,
		"diff": story().diff if story() != null else "easy", "san": day_rules.san, "viol": day_rules.viol, "moving": player.moving, "running": player.sprinting,
		"seated": day_rules.seated, "night": SchoolClock.is_night(day_rules.tsec), "need_where": SchoolClock.need_where(day_rules.tsec), "tile": tile,
		"on_field": day_rules.on_field(session.world_id, w), "in_classroom": day_rules.in_classroom_here(session.world_id, w),
		"game_clock": day_rules.game_clock(), "active_seconds": day_rules.active_seconds, "pressure_anomaly": float(day_rules.pressure()["anomaly"]), "bag": bag.bag if bag != null else [],
		"exposed_pack": day_rules.pack_exposed(),
		"reaction_window_mul": wuda_kid().reaction_window_mul(), "item_names": item_names, "dead": story() != null and story().dead, "hiding": watcher != null and bool(watcher.hide["on"]),
		"patrol_chase": watcher != null and watcher.local_chase(), "choice_open": ui.choice_open(), "brolly": items() != null and items().brolly_up,
		"inspection_quiet": day_rules.inspection_pending() or day_rules.inspection_upcoming() or float(day_rules.inspection.get("calm", 0.0)) > 0.0,
		"reading_counterfoil": day_rules.seat_card.reading(session.world_id, day_rules.active_seconds),
		"in_lift": session.world_id in ElevatorModule.RIDE_ROOMS, "can_stand": _can_stand.bind(room, float(p[1])), "drain_mul": _drain_mul()}


## The chalk writing (game/presentation/world/campus/chalk_notes.gd): the forecast of the next anomaly and the truancy warnings.
var _skip_on := false


func _chalk_step(delta: float, weird: AnomalyModule, day_rules: SchoolModule, room: Variant, pose: Dictionary) -> bool:
	var world := _campus_world()
	if world == null or world.chalk == null:
		return false
	var p: Array = pose["position"]
	var yaw := float(pose["yaw"])
	var rd: Dictionary = room if room is Dictionary else {}
	var w := CampusGeometry.to_world(room, float(p[0]), float(p[2]))
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	var here := Vector3(float(p[0]), float(p[1]), float(p[2]))
	var playing := not story().dead and not get_tree().paused and not opening_busy()
	var shown := false
	if playing and weird.warning_visible():
		var text := SchoolClock.fmt_clock(roundf(day_rules.tsec + float(weird.an["next"]) * SchoolClock.rate_at(day_rules.tsec) / 60.0))
		shown = world.chalk.update_forecast(true, text, rd, w, fwd, here, delta)
	else:
		world.chalk.clear_forecast()
	_skip_on = ChalkNotes.skip_active(day_rules.wrong, day_rules.viol, _skip_on) and playing and not day_rules.inspection_active()
	world.chalk.update_skip(delta, _skip_on, day_rules.viol, rd, here)
	return shown


## The seen-but-harmless things (game/presentation/world/campus/phantoms.gd): the low-SAN figure at the edge of the view, the far figure, the smile.
func _phantom_step(delta: float, day_rules: SchoolModule, room: Variant, pose: Dictionary, weird: AnomalyModule) -> void:
	var world := _campus_world()
	if world == null or world.phantoms == null:
		return
	var ph := world.phantoms
	var p: Array = pose["position"]
	var cam := player.scene_camera_transform().origin
	var ang := CampusGeometry.ang_from_yaw(float(pose["yaw"]))
	var h := float(p[1])
	var playing := not story().dead and not get_tree().paused and not opening_busy() and not ui.choice_open() and not ui.terminal_open() and not phone_open() and not driving()
	var stand := func(w: Vector2) -> bool: return _can_stand(w, room, h)
	var busy_anomaly := weird != null and weird.is_active()
	var perceptual_san := lerpf(100.0, day_rules.san, float(settings.get_int("hallucination")) / 100.0)
	ph.hallucinate(delta, playing and not busy_anomaly, perceptual_san, cam, ang, room, h, stand)
	var watcher := patrol()
	var dark: bool = room != null or SchoolClock.is_night(day_rules.tsec)
	var calm := playing and not busy_anomaly and not (watcher != null and watcher.local_chase()) and not player.hiding
	var inv := items()
	ph.apparition(delta, calm, dark, inv != null and inv.torch_on, perceptual_san, cam, ang, room, h, stand, _line_clear.bind(room))
	ph.tick_smile(delta, cam)
	var tl := tales()
	if world.canteen_view != null and tl != null:
		var csc := CampusGeometry.to_scene(room, CampusGeometry.to_world(room, float(p[0]), float(p[2])))
		world.canteen_view.update(session.world_id == CanteenView.ROOM and tl.canteen_open(), csc, tl.ate())
	if world.mirror_view != null and tl != null:
		if world.mirror_view.count() == 0:
			world.mirror_view.build(room if room is Dictionary else {}, tl.mirrors(session.world_id))
		world.mirror_view.update(delta, CampusGeometry.to_world(room, float(p[0]), float(p[2])), ang, day_rules.san, tl.raise, playing)


func _anomaly_step(delta: float, day_rules: SchoolModule, room: Variant, pose: Dictionary) -> void:
	var weird := anomaly()
	if weird == null:
		return
	var ctx := _anomaly_context(room, pose)
	weird.set_context(ctx)
	weird.warning_seen(_chalk_step(delta, weird, day_rules, room, pose))
	CampusWorld.pending_traces = weird.traces
	var tw := _campus_world()
	if tw != null:
		tw.sync_traces(weird.traces)
		if campus() != null and campus().is_stairwell(session.world_id):
			tw.update_shaft_previews(float(pose["position"][1]))
	_phantom_step(delta, day_rules, room, pose, weird)
	weird.tick(delta)
	var omen := weird.hear_rain(weird.rain_cycle(), session.world_id, weird.is_active())
	for e: Dictionary in weird.take_events():
		match e["kind"]:
			"rain_moth": fact({"kind": "rain_moth"})
			"cola_report":
				if patrol() != null: patrol().use_sense(patrol().cola_report(e["scene"], Vector2(e["x"], e["y"])))
			"clue":
				if runscore() != null:
					runscore().add_clue(String(e["id"]), school().day)
			"notice":
				ui.show_notice(String(e["text"]))
			"smile":
				var sw := _campus_world()
				if sw != null and sw.phantoms != null:
					var cp := player.scene_camera_transform().origin
					sw.phantoms.reduce_flash = settings.get_int("reduce_flash") == 1
					sw.phantoms.show_smile(String(e["mode"]), cp, CampusGeometry.ang_from_yaw(player.rotation.y))
					if e["mode"] == "jump":
						ui.flash_hurt(0.6)
				# SFX.smile: behind you a held-in giggle; in your face a scream at the ear.
				if e["mode"] == "jump":
					audio.play("threat.smileJump")
				else:
					audio.play("threat.smileBack", {"pan": 0.3, "lp": 0.8})
			"hurt":
				if anomaly() != null and anomaly().active_id() != "":
					fact({"kind": "anomaly", "phase": "hurt", "id": anomaly().active_id()})
				day_rules.change_san(-float(e["amount"]), 0.0)
				ui.flash_hurt(0.4 if e.get("quiet", false) else 0.65)
				audio.play("foley.colaHit", {"k": 0.4 if e.get("quiet", false) else 0.8})
				ui.show_notice(String(e["msg"]))
			"san":
				day_rules.change_san(float(e["amount"]), float(e.get("min", -INF)), float(e.get("max", INF)))
			"violation":
				day_rules.add_violation(float(e["amount"]))
			"remove_item":
				if items() != null:
					items().remove(String(e["id"]))
			"advance_time":
				day_rules.advance_game_time(float(e["minutes"]))
			"turn":
				var cur := player.capture_pose()
				var turned: Dictionary = cur.duplicate(true)
				turned["yaw"] = wrapf(float(cur["yaw"]) + float(e["angle"]), -PI, PI)
				player.place(turned)
			"choice":
				_open_anomaly_choice(e)
			"kill":
				kill(String(e["msg"]), String(e["fx"]), String(e["source"]))
				return

	if not omen.is_empty(): ui.show_notice(omen)


func _open_anomaly_choice(e: Dictionary) -> void:
	var ids: Array = e["ids"]
	_choice_count += 1
	var mine := _choice_count
	_choice_handler = func(index: int) -> void:
		var weird := anomaly()
		if weird == null or mine != _choice_count:
			return
		if index < 0:
			index = randi() % ids.size() # "算了" or the timeout: random like the old timed choice
		if index < ids.size():
			weird.choose(String(ids[index]))
	_choice_left = float(e["timeout"])
	_lock_document()
	ui.show_choice(String(e["text"]), e["labels"], false)
	ui.show_choice_timer(_choice_left)


func _open_choice(choice: Dictionary) -> void:
	var values: Array = choice["values"]
	_choice_handler = func(index: int) -> void:
		var lift := elevator()
		if index >= 0 and index < values.size() and lift != null:
			_apply_result(lift.press(values[index], session.world_id, player.capture_pose()))
	_lock_document()
	ui.show_choice(String(choice["text"]), choice["labels"])


func _choice_made(index: int) -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.choice(index)
		return
	_choice_left = 0.0
	ui.hide_choice()
	if index == -2:
		index = -1
	var handler := _choice_handler
	_choice_handler = Callable()
	if session != null and session.running and not get_tree().paused:
		player.enabled = true
		_resume_mouse()
	if handler.is_valid():
		handler.call(index)


func _lift_close() -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.send("lift_close")
		return
	var lift := elevator()
	var room: Variant = campus().room(session.world_id) if campus() != null and session != null else null
	if lift == null or room == null:
		return
	var p: Array = player.capture_pose()["position"]
	lift.close_door(session.world_id, CampusGeometry.to_world(room, float(p[0]), float(p[2])))


## Switch scene inside the running session (old doEnterRoom / doExitRoom). Seamless moves keep input.
func travel(world_id: String, pose: Dictionary, seamless: bool, buffer_visuals: bool = false) -> String:
	if is_instance_valid(debug_flow): debug_flow.location_changing()
	var keep_global := seamless and router.same_space(session.world_id, world_id)
	var global_pose := router.resident.space.global_pose(session.world_id, player.capture_pose()) if keep_global else {}
	var velocity_before := player.velocity
	var error := router.switch_to(world_id, keep_global or (buffer_visuals and router.same_space(session.world_id, world_id)))
	if not error.is_empty():
		ui.show_notice(error)
		return error
	var from_world := session.world_id
	if from_world != world_id and is_instance_valid(_hands): _hands.cancel_action()
	_clear_plane()
	rules_dlc_flow.cancel()
	if patrol() != null and from_world != world_id and school() != null:
		var pp: Array = player.capture_pose()["position"]
		var from_room: Variant = campus().room(from_world)
		patrol().set_context(_patrol_context(from_room, player.capture_pose()))
		patrol().left_scene(from_world, world_id)
	if from_world != world_id and campus() != null and (campus().is_stairwell(world_id) or campus().is_stairwell(from_world)) and not seamless:
		audio.play("foley.stairs")
	session.world_id = world_id
	if dread() != null and from_world != world_id:
		dread().set_context(_dread_context())
		dread().enter(world_id)
		_apply_dread_events()
	if atmos() != null and from_world != world_id:
		atmos().enter(world_id)
		_apply_atmos_events()
	if runscore() != null and from_world != world_id:
		runscore().enter_room(world_id)
		_runlog_room(world_id)
	_enter_cool = 0.0 if seamless else 0.9
	if keep_global:
		player.place(router.resident.space.local_pose(world_id, global_pose), false)
		player.velocity = velocity_before
	elif seamless:
		player.place(pose, true)
	else:
		player.restore_pose(pose)
	if school() != null and not player.network_driven:
		var was_seated := player.seated
		player.seated = school().reconcile_seat(world_id, player.capture_pose())
		if was_seated != player.seated: player.reset_view()
	maze_flow.changed_world()
	inception_flow.changed_world()
	_sync_world()
	_hint_cooldown = 0.0
	if from_world != world_id: campus_extension.enter(world_id)
	return ""


func _location_name() -> String:
	var rules := campus()
	if rules == null or session == null or not rules.knows(session.world_id):
		return "移植测试场景"
	if session.world_id != "out": return String(rules.room(session.world_id)["name"])
	if school() == null: return "武大附中 · 校园"
	var feet := player.position
	return school().place_name("out", feet.y, CampusGeometry.to_world(null, feet.x, feet.z))


func _interact(id: StringName) -> void:
	if is_instance_valid(lan) and lan.playing():
		lan.send("interact")
		return
	if session != null and not get_tree().paused:
		session.interact(id)


var _hands: HandsView


func _attach_hands() -> void:
	var camera := _drive_view.camera if is_instance_valid(_drive_view) and _at_wheel else player.camera
	if not is_instance_valid(_hands):
		_hands = HandsView.new()
		_hands.name = "Hands"
		camera.add_child(_hands)
	elif _hands.get_parent() != camera:
		_hands.cancel_action()
		_hands.reparent(camera, false)
	_hands.set_character(session.character_id)


func _play_hand_action(action: String, item: String = "", contact: Dictionary = {}) -> void:
	if session == null or not is_instance_valid(player.camera) or story().over() or lan.spectating(): return
	_attach_hands()
	var target := _hand_contact(contact, action)
	_hands.play_action(action, item, target)
	if action in ["pickup", "drop"] and target.is_finite():
		var point := router.coordinate_frame.to_local(target)
		var uid := String(contact.get("uid", ""))
		_ground_handoff = {"action": action, "item": item, "world": session.world_id,
			"point": point, "uid": uid, "site": String(contact.get("site", "")), "started": true}
		var world := _campus_world()
		if action == "pickup" and world != null and is_instance_valid(world.ground_items):
			var origin := world.ground_items.unit_pose(item, point, uid)
			if origin.origin.is_finite(): _hands.set_pickup_origin(origin)
	elif not _ground_handoff.is_empty():
		_ground_handoff.clear()
		_ground_step(items())


## The authoritative target is in its room's coordinates. Only the local camera
## projects the contact into a reachable pose, including across seamless doors.
func _hand_contact(contact: Dictionary, action: String = "") -> Vector3:
	if contact.is_empty(): return Vector3.INF
	if contact.get("fixture","")=="west_reader":
		var outside := _campus_world()
		if outside and outside.resident: outside = router.resident.regions.get("out") as CampusWorld
		return outside.west_paper_slot() if outside and outside.scene_id=="out" else Vector3.INF
	var room: Variant = campus().room(session.world_id)
	var point := Vector3.INF
	if contact.has("position"):
		var p: Array = contact.position
		point = Vector3(p[0], p[1], p[2])
		var source := String(contact.get("world", session.world_id))
		if source != session.world_id:
			if not router.same_space(source, session.world_id): return Vector3.INF
			var space := router.resident.space
			point = space.frame(session.world_id).affine_inverse() * (space.frame(source) * point)
	elif contact.has("computer"):
		var xy: Array = contact.computer
		if room != null: point = CampusArchitecture.computer_contact(room,Vector2(xy[0],xy[1]),action)
	elif contact.has("mark"):
		var mark: Dictionary = contact.mark
		var at := CampusGeometry.to_scene(room, Vector2(mark.x, mark.y))
		point = Vector3(at.x, float(mark.h) + float(mark.get("f", 0.0)), at.y)
	elif room != null and contact.has("cell"):
		var cell := CampusGeometry.tile_center(room,int(contact.cell[0]),int(contact.cell[1]))
		if action in ["keyboard","usb"]:
			point = CampusArchitecture.computer_contact(room,cell,action)
		else:
			var at := CampusGeometry.to_scene(room,cell)
			point = Vector3(at.x,.68,at.y)
	elif room != null and contact.has("door"):
		for door: Dictionary in room.get("doors", []):
			if door.key != contact.door.key or not door.has("leaf"): continue
			# The stile farthest from the perpendicular leaf is the handle side.
			var leaf := CampusGeometry.door_leaf_rect(door, not contact.door.open)
			var hinge := CampusGeometry.door_leaf_rect(door, contact.door.open).get_center()
			var along := Vector2.RIGHT if leaf.size.x > leaf.size.y else Vector2.DOWN
			var center := leaf.get_center()
			var span := maxf(leaf.size.x, leaf.size.y)
			var latch := center + along * signf((center - hinge).dot(along)) * span * .38
			point = Vector3(latch.x, 1.01, latch.y)
			break
	return router.coordinate_frame.to_global(point) if point.is_finite() else Vector3.INF


## While the launched app sits idle on the main menu the frame rate drops to 30 (or the player's lower limit);
## any input, animation or open panel restores the normal limit at once. Embedded apps (tests) are untouched.
const MENU_IDLE_FPS := 30
var _menu_fps_capped := false


func _menu_frame_cap() -> void:
	var cap := ui.menu_entrance and session == null and ui.menu_idle()
	if cap == _menu_fps_capped: return
	_menu_fps_capped = cap
	var limit := settings.get_int("fps_limit")
	if cap:
		Engine.max_fps = MENU_IDLE_FPS if limit == 0 or limit > MENU_IDLE_FPS else limit
	else:
		RenderQuality.apply_frame_limit(limit, settings.get_int("vsync") == 1)


var _stream_tick := 0.0


func _process(delta: float) -> void:
	var crossing := ""
	if session != null and not get_tree().paused and is_instance_valid(router.resident):
		crossing = router.resident.waiting_region()
	ui.step_crossing(crossing, delta)
	atmosphere_view.step(self, delta)
	if session != null and not get_tree().paused:
		_atmos_join_grace = maxf(0.0, _atmos_join_grace - delta)
		playtest.horror.observe_atmos(delta, player.rotation.y, player.moving, player.hiding)
	_stream_tick -= delta
	if session != null and not get_tree().paused and _stream_tick <= 0.0:
		_stream_tick = 0.2
		router.prefetch(player.position)
		ui.show_guidance(_guidance_text())
	_menu_frame_cap()
	if is_instance_valid(archive_flow) and archive_flow.active(): return
	if session != null and player != null and player.camera != null:
		if patrol()!=null and patrol().nav.maze!=null: patrol().nav.maze.warm_step()
		_attach_hands()
		var shown := not get_tree().paused and not story().over() and not opening_busy() and not is_instance_valid(debug_flow.preview) and not lan.spectating()
		var in_car := is_instance_valid(_drive_view)
		var steer := 0.0
		if in_car and garage() != null and garage().chase is Dictionary:
			var drive: Dictionary = garage().chase
			steer = float(drive.get("steering", 0.0))
			audio.set_owned_pitch("car_engine", lerpf(.68, 1.54, float(drive["speed"]) / CarChaseRules.MAX_SPEED))
			var pursuit := clampf(float(drive["pursuit"]) / CarChaseRules.PURSUIT_LIMIT, 0.0, 1.0)
			audio.drive_pursuit(delta, pursuit if shown else 0.0, float(settings.get_int("horror_audio")) / 100.0)
		_hands.set_driving(in_car and _at_wheel, steer)
		_hands.set_crouched(player.hiding or (body() != null and body().treat != null))
		shown = shown and (not in_car or _at_wheel)
		var inv := items()
		var torch_lit := inv != null and inv.torch_on and inv.has("torch")
		_hands.update(delta, torch_lit, inv != null and inv.brolly_up, phone_open() and not snake_open(), shown, player.moving, player.sprinting)
		if not _ground_handoff.is_empty():
			if not shown or _hands.action_name() != _ground_handoff.action:
				_ground_handoff.clear()
				_ground_step(inv)
			elif _hands.has_transferred():
				if _ground_handoff.action == "drop":
					_ground_handoff.release = _hands.release_pose()
					_ground_step(inv)
					_ground_handoff.clear()
				else:
					_ground_handoff.clear()
					_ground_step(inv)
			elif _ground_handoff.started:
				_ground_handoff.started = false
				_ground_step(inv)
		var cw := _campus_world()
		if cw != null and cw.lighting != null and cw.lighting.cam_light != null:
			_hands.light(cw.lighting.cam_light.light_energy, cw.lighting.cam_light.light_color, torch_lit)
	var m := "menu"
	if session != null and not get_tree().paused and not opening_busy():
		m = "death" if story().dead else "play"
	playtest.frame(delta, m)
	if playtest.recording and m == "play":
		var weird := anomaly()
		var watcher := patrol()
		var an_id := weird.active_id() if weird != null else ""
		playtest.horror_frame(delta, {"anomaly": an_id != "", "lethal": an_id != "" and bool(AnomalyModule.DEFS.get(an_id, {}).get("lethal", false)),
			"chase": watcher != null and watcher.local_chase(), "inspection": school() != null and school().inspection_active(),
			"blackout": weird != null and weird.blackout_now(), "hiding": watcher != null and bool(watcher.hide["on"]),
			"yaw": float(player.capture_pose()["yaw"]), "dead": story().dead})


## F9 (debug build or --dev): the developer tools.
func _toggle_debug() -> void:
	if is_instance_valid(lan) and lan.active():
		lan.open()
		return
	if not DebugPanel.enabled():
		return
	if debug_panel == null:
		debug_panel = DebugPanel.new(audio._index)
		ui.get_node("Root").add_child(debug_panel)
		debug_panel.closed.connect(func() -> void:
			debug_flow.cancel()
			if session != null and player.enabled and not get_tree().paused and not ui.touch_enabled():
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED)
		debug_panel.action.connect(debug_flow.command)
		debug_panel.sound_play.connect(func(id: String) -> void: audio.audition(id))
		debug_panel.sound_stop.connect(audio.stop_audition)
		debug_panel.playtest_toggled.connect(func() -> void:
			if playtest.recording:
				playtest.stop()
			else:
				playtest.start(settings.values, get_viewport().get_visible_rect().size)
			debug_panel.set_playtest(playtest.recording, playtest.data.get("events", []).size(), not playtest.data.is_empty()))
		debug_panel.playtest_note.connect(func(t: String) -> void:
			debug_panel.say("已记入" if playtest.note(t, _playtest_state()) else "先开始记录，并写一句话")
			debug_panel.set_playtest(playtest.recording, playtest.data.get("events", []).size(), not playtest.data.is_empty()))
		debug_panel.clear_debug_records.connect(func() -> void: debug_panel.say("已清除 %d 条调试记录" % runs().remove_debug()))
		debug_panel.mark_untrusted.connect(func() -> void:
			if runscore() != null:
				debug_flow.dirty()
				debug_panel.say("本局已标为调试局：不计成就、真实评级与速通最佳")
			else:
				debug_panel.say("没有进行中的一局"))
	if debug_panel.visible:
		if debug_panel.collapsed:
			debug_panel.set_collapsed(false)
		else:
			debug_panel.dismiss()
			return
	else:
		debug_panel.show()
	if debug_panel.visible:
		debug_flow.dirty()
		player.clear_input()
		ui.clear_touch()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		debug_panel.set_playtest(playtest.recording, playtest.data.get("events", []).size(), not playtest.data.is_empty())
		debug_flow.refresh()


func _playtest_state() -> Dictionary:
	if session == null:
		return {}
	return {"day": school().day, "gameMinutes": school().tsec, "room": session.world_id, "san": school().san}


func _resume_mouse() -> void:
	# Browsers require a fresh click for pointer lock after an async scene change.
	# PlayerController receives that click directly during gameplay.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if ui.touch_enabled() or OS.has_feature("web") else Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if ui.loading() or exam_flow.panel_visible(): return
	if driving() and ui._mode == "play" and event.is_action_pressed("interact") and not event.is_echo():
		_reply_drive()
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(lan) and lan.playing() and event.is_action_pressed("pause") and not event.is_echo():
		if lan._paused: lan.resume()
		else: lan.pause()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_F2,KEY_F9]:
		_toggle_debug()
		get_viewport().set_input_as_handled()
		return
	if opening_busy():
		if _opening_cut != null and _opening_cut.on:
			return
		if event.is_action_pressed("pause"):
			ui._end_opening(true)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
			ui._next_opening()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause") and not event.is_echo() and session != null:
		if get_tree().paused:
			resume_game()
		else:
			pause_game()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_OS_MEMORY_WARNING and is_node_ready():
		if is_instance_valid(router.resident): router.resident.trim_memory(true)
		else: SchoolObjectModels.release_catalogues()
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED] and is_node_ready():
		_set_device_brightness(-1)
		if _death_phase == "dream_wake":
			_pause_after_dream_wake = true
		else:
			pause_game()
	if what in [NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED] and is_node_ready() and not GameSettings.can_toggle_fullscreen():
		_apply_window_mode.call_deferred()


func _unhandled_key_input(event: InputEvent) -> void:
	if ui.loading() or exam_flow.active(): return
	if is_instance_valid(debug_flow) and debug_flow.blocks_simulation(): return
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and exam_flow.course_visible():
		if key.keycode == KEY_ESCAPE: exam_flow.close_course()
		get_viewport().set_input_as_handled()
		return
	if key != null and key.pressed and not key.echo and snake_open():
		if key.keycode == KEY_ESCAPE:
			_stop_snake()
		get_viewport().set_input_as_handled()
		return
	if key != null and key.pressed and not key.echo and phone_open():
		if key.keycode == KEY_ESCAPE:
			if not _phone_panel.close_photo(): _close_phone()
		elif phone() != null and phone().page == "plane" and key.keycode in [KEY_SPACE, KEY_W]:
			_phone_flap()
		get_viewport().set_input_as_handled()
		return
	if key != null and key.is_action_pressed("lesson") and days() != null and session != null and not story().over():
		_lesson_press()
		get_viewport().set_input_as_handled()
		return
	if key != null and key.is_action_pressed("notes") and investigation() != null and player.enabled and not story().over():
		_show_notes("")
		get_viewport().set_input_as_handled()
		return
	if key != null and key.is_action_pressed("map") and session != null and player.enabled:
		_show_map()
		get_viewport().set_input_as_handled()
		return
	if key != null and key.is_action_pressed("think") and facilities() != null and player.enabled and not story().over():
		if is_instance_valid(lan) and lan.playing(): lan.send("think")
		else:
			facilities().set_context(_facility_context())
			facilities().think()
			_apply_facility_events()
		get_viewport().set_input_as_handled()
		return
	if key != null and key.is_action_pressed("mute") and audio != null:
		audio.muted = not audio.muted
		ui.show_notice("声音：关" if audio.muted else "声音：开")
		get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	_set_device_brightness(-1)
	if is_instance_valid(lan): lan.stop()
	_cancel_cinematics()
	if session != null:
		_unwire(session)
		session.stop()
	CampusData.clear_caches()
	HorrorKit.clear_cache()
	DeathShots.clear_cache()
	if get_tree() != null:
		get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
