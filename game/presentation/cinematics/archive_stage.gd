class_name ArchiveStage
extends Node3D
## Disposable presentation-only stage. No GameSession, profile, achievements or save callbacks.
signal finished
const PLAYER := preload("res://game/presentation/actors/player.tscn")
var router: WorldRouter
var player: PlayerController
var audio: AudioFx
var ui: GameUI
var settings: GameSettings
var cut: Node
var death: DeathCG
var on := false
var elapsed := 0.0
var duration := 0.0
var _lift: ElevatorModule
var _film: CanvasLayer
var _skip: CanvasLayer
var _stop: Button
var _clock := 700.0
var _paper_file: Dictionary = {}
var _reading_paper := false
var _previous_camera: Camera3D
var _previous_mode := ""

# Map cells, measured from the room's own origin. The third value is the
# sightline in degrees. Outdoor anchors below follow the active campus layout.
const ROOM_SITES := {
	"misread":Vector3(28.4,4.5,20), "patrol":Vector3(25.5,17.5,90),
	"garage":Vector3(42.5,13.5,90), "car_entry":Vector3(35.9,6.55,0),
	"san":Vector3(13.5,13.5,0), "assimilation":Vector3(15.7,13.5,0),
	"trash":Vector3(5.5,8.4,0), "liftdoor":Vector3(12.5,18.2,180),
	"an:rite":Vector3(18.5,7.5,30), "an:twin":Vector3(16.5,10.5,0),
	"campus_fall":Vector3(24.5,3.5,-40), "paper_sender":Vector3(15.5,4.5,0),
	"window_gaze":Vector3(36.5,6.5,0), "mirror":Vector3(59.3,18.4,-90),
	"laugh":Vector3(26.5,17.4,90), "x.rules.knock":Vector3(12.4,7.4,0),
}

static func _outside_pose(id: String) -> Dictionary:
	var campus := CampusData.campus()
	var outside := CampusData.layout("out")
	var fallback: Dictionary = CampusData.archive().outdoor
	var at := CampusGeometry.to_scene(null,Vector2(fallback.x,fallback.y))
	var heading := -PI*.5
	match id:
		"an:exercise":
			at = CampusLandmarks.point(outside,campus,"playground")
			heading = PI
		"an:rain": at = CampusLandmarks.point(outside,campus,"garden")
		"an:moth": at = CampusLandmarks.on_plot(outside,"plaza",Vector2(.5,.5))
		"an:cup": at = CampusLandmarks.on_plot(outside,"teach",Vector2(.63,1),Vector2(0,1.9))
		"car_chase": at = CampusLandmarks.on_plot(outside,"garage",Vector2(.5,1),Vector2(0,1.7))
		"trap_out","an:necker","trap_wall":
			at = CampusLandmarks.point(outside,campus,"northgate")
			if id=="an:necker": at.x -= 6
			if id=="trap_wall": at.x += 6
		"trap_beg":
			at = CampusLandmarks.point(outside,campus,"westgate")
			heading = PI
		_: heading = float(fallback.ang)
	return {"position":[at.x,CampusGeometry.outdoor_height(outside,at),at.y],"yaw":CampusGeometry.yaw_from_ang(heading),"pitch":0.0}

static func seconds_for(entry: Dictionary) -> float:
	var kind := String(entry.get("cut",""))
	if kind == "opening": return OpeningCut.DUR_FULL
	if kind in ["void_in","void_out"]: return 7.0 if kind=="void_in" else 6.0
	if kind != "":
		return EndingCut.PAPER_SECONDS if entry.get("end")=="facePaper" or kind==EndingCut.PAPER_REVIEW else float(EndingCut.DEFS.get(kind,{}).get("dur",0))
	var effect := String(entry.get("fx",""))
	return DeathCG.duration(DeathCG.resolve(String(entry.get("id","")),effect),0.0)

func begin(entry: Dictionary, worlds: Array[WorldDefinition], view: GameUI, options: GameSettings, muted: bool = false, character: String = StudentCast.DEFAULT, omen_only: bool = false) -> String:
	var kind := String(entry.get("cut",""))
	# Archive records carry a persistent source ID. Direct previews can use just a world and effect.
	var source := String(entry.get("id",""))
	var scene := DeathCG.resolve(source,String(entry.get("fx",""))) if kind.is_empty() else ""
	var shot_duration := DeathCG.duration(scene,0.0) if kind.is_empty() else seconds_for(entry)
	if shot_duration <= 0: return "未找到档案演出。"
	var stage := "out" if kind=="face" else String(entry.get("stage",""))
	var caller_camera := get_viewport().get_camera_3d()
	process_mode = Node.PROCESS_MODE_ALWAYS
	router = WorldRouter.new()
	router.worlds = worlds
	router.world_preparing.connect(func(world: Node3D) -> void:
		if world is CampusWorld:
			world.render_options = options.graphics()
			if kind.is_empty():
				world.archive_view = CampusWorld.ArchiveView.SITE if DeathSceneCatalog.uses_live_world(scene) else CampusWorld.ArchiveView.LIGHT_ONLY)
	add_child(router)
	var error := router.switch_to(stage)
	if not error.is_empty():
		router.free()
		router = null
		return error
	ui = view
	settings = options
	_paper_file = entry if entry.get("end") == "facePaper" else {}
	_reading_paper = false
	_previous_camera = caller_camera
	_previous_mode = ui._mode
	player = PLAYER.instantiate()
	add_child(player)
	player.enabled = false
	player.view_motion.shake_enabled = settings.get_int("shake") == 1
	player.set_physics_process(false)
	RenderQuality.apply_torch(player.camera.get_node("Torch"),settings.get_int("lighting_detail"),settings.graphics())
	player.camera.make_current()
	audio = AudioFx.new()
	add_child(audio)
	audio.volume = settings.get_int("vol") / 100.0
	audio.muted = muted
	audio.ambience = false
	_clock = float(entry.get("hour",700.0/60.0))*60.0
	var pose: Dictionary
	if kind in ["opening", "false_normal"]:
		pose = CampusData.rules().start_pose()
		player.seated = true
	elif stage == "out":
		pose = _outside_pose(source)
	elif stage == MazeModule.ROOM:
		var rng := RandomNumberGenerator.new()
		rng.seed = 97
		pose = CampusData.maze_geometry().spawn(rng)
	elif entry.has("at"):
		var room: Dictionary = CampusData.rules().room(stage)
		var at: Dictionary = entry["at"]
		var p := CampusGeometry.to_scene(room,Vector2(room["ox"]+at["c"]*room["tw"],room["oy"]+at["r"]*room["th"]))
		pose = {"position":[p.x,0,p.y],"yaw":CampusGeometry.yaw_from_ang(at["ang"]),"pitch":0.0}
	elif source in ["window_gaze","paper_sender"]:
		var room: Dictionary = CampusData.rules().room(stage)
		var windows := WindowGazeModule.new(CampusData.rooms()).windows(stage)
		pose = CampusData.rules().default_spawn(stage)
		for window: Dictionary in windows:
			# The archive uses the same outside-wall window and obstruction rule
			# as the live gaze and paper modules, including the current map origin.
			var position: Vector2 = window.p + Vector2(0,window.nz)*room.th*2.2
			if CampusGeometry.tile_at(room,position) != ".": continue
			var p := CampusGeometry.to_scene(room,position)
			pose = {"position":[p.x,0,p.y],"yaw":0.0 if window.nz==1 else PI,"pitch":0.0}
			break
	elif source == EntranceExam.CAUGHT_SOURCE:
		pose = CampusData.rules().start_pose()
		player.seated = true
	elif kind.is_empty() and ROOM_SITES.has(source):
		var cell: Vector3 = ROOM_SITES[source]
		var room: Dictionary = CampusData.rules().room(stage)
		var p := CampusGeometry.to_scene(room,Vector2(room.ox + cell.x*room.tw,room.oy + cell.y*room.th))
		pose = {"position":[p.x,0,p.y],"yaw":deg_to_rad(cell.z),"pitch":0.0}
	else:
		pose = CampusData.rules().default_spawn(stage)
	player.restore_pose(pose)
	on = true
	ui.set_mode("replay")
	ui.cut_mode(true)
	_light()
	if kind == "opening":
		var classroom := ClassmatesView.new()
		router.world_instance().add_child(classroom)
		var mates := ClassmatesModule.new(CampusData.rooms())
		mates.set_seed("archive")
		classroom.build(CampusData.rules().room(stage),mates.layout(stage)["seats"])
		var opening := OpeningCut.new()
		cut = opening
		add_child(opening)
		opening.audio = audio
		opening.finished.connect(func(_skipped: bool) -> void: _done())
		opening.begin(router.world_instance(),CampusData.rules().room(stage),player,ui,false,character)
	elif kind in ["void_in","void_out"]:
		_lift = ElevatorModule.new(CampusData.rooms())
		_lift.reset()
		var maze := MazeCut.new()
		cut = maze
		add_child(maze)
		var context := MazeCutStage.new()
		context.player = player
		context.ui = ui
		context.audio = audio
		context.settings = settings
		context.geometry = CampusData.maze_geometry()
		context.elevator = _lift
		context.campus = CampusData.rules()
		context.scene = func() -> String: return String(router.current.world_id)
		context.can_stand = _can_stand
		maze.finished.connect(_done)
		var door: Dictionary = context.geometry.cfg["exits"][0] if kind == "void_out" else {}
		maze.begin_stage("in" if kind == "void_in" else "out",context,door,_exit_maze)
		maze._controls.hide()
	elif kind != "":
		var ending := EndingCut.new()
		cut = ending
		add_child(ending)
		ending.audio = audio
		ending.finished.connect(func(_skipped: bool) -> void: _done())
		if kind == "portal": (router.world_instance() as CampusWorld).show_portal(true)
		var opts := {"tsec":_clock, "paper_exit":entry.get("end") == "facePaper", "character":character,
			"reduce_flash":settings.get_int("reduce_flash") == 1}
		if opts["paper_exit"]:
			opts["card_backdrop"] = true
			(router.world_instance() as CampusWorld).show_west_trial(1)
		if kind == "car": opts["switch"] = _car_out
		ending.begin(EndingCut.PAPER_REVIEW if opts.paper_exit else kind,router.world_instance(),CampusData.campus(),player,ui,Callable(),opts)
	else:
		death = DeathCG.new()
		add_child(death)
		death.audio = audio
		death.character = character
		death.options = settings
		duration = shot_duration*float(DeathSceneCatalog.BEATS[scene].omen[1]) if omen_only else shot_duration
		death.begin_live(scene,player,router.world_instance(),ui,shot_duration,settings.get_int("reduce_flash") != 0)
	if is_instance_valid(cut):
		cut.set_process_input(false)
		cut.set_process_unhandled_input(false)
	_film = CanvasLayer.new()
	_film.layer = -1
	add_child(_film)
	var film := ColorRect.new()
	film.mouse_filter = Control.MOUSE_FILTER_IGNORE
	film.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var grain := ShaderMaterial.new()
	grain.shader = preload("res://game/presentation/cinematics/archive_projection.gdshader")
	grain.set_shader_parameter("grain", ReferenceFinishes.material("P09", 0).albedo_texture)
	film.material = grain
	_film.add_child(film)
	_skip = CanvasLayer.new()
	_skip.layer = 20
	add_child(_skip)
	_stop = Button.new()
	_stop.text = "返回档案馆"
	_stop.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_stop.position = Vector2(-194,-74)
	_stop.size = Vector2(170,50)
	_stop.pressed.connect(_done)
	_skip.add_child(_stop)
	return ""

func _light() -> void:
	var world := router.world_instance() as CampusWorld
	if world != null and world.lighting != null:
		world.lighting.update(0,_clock,player.camera)
		ui.scene_post().parameter("exposure",world.lighting.post_exposure)

func _can_stand(w: Vector2, room: Dictionary, height: float) -> bool:
	var p := CampusGeometry.to_scene(room,w)
	var shape := SphereShape3D.new()
	shape.radius = CampusGeometry.PRAD*CampusGeometry.U2M
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	query.transform = Transform3D(Basis(),Vector3(p.x,height+.9,p.y))
	return get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func _exit_maze() -> void:
	var travel: Dictionary = _lift.leave_maze("exit1")["travel"]
	router.switch_to(travel["world"])
	player.restore_pose(travel["pose"])
	_light()

func _car_out() -> Node3D:
	router.switch_to("out")
	_light()
	return router.world_instance()

func _process(dt: float) -> void:
	if not on: return
	elapsed += dt
	if is_instance_valid(_stop): _stop.disabled = elapsed < .4
	audio.update(dt,{"dead":true})
	if death != null:
		death.update(elapsed)
		if elapsed >= duration: _done()

func _input(event: InputEvent) -> void:
	if not on or _reading_paper: return
	var key: bool = event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_SPACE,KEY_ENTER,KEY_ESCAPE]
	var tap: bool = event is InputEventScreenTouch and event.pressed
	var click: bool = event is InputEventMouseButton and event.pressed
	if key or tap or click:
		get_viewport().set_input_as_handled()
		if elapsed >= .4: _done()

func _done() -> void:
	if not on: return
	if not _paper_file.is_empty() and not _reading_paper:
		if cut is EndingCut and (cut as EndingCut).on:
			(cut as EndingCut).end(true)
			return
		_reading_paper = true
		if is_instance_valid(_film): _film.hide()
		if is_instance_valid(_skip): _skip.hide()
		ui.cut_mode(false)
		ui.show_ending(String(_paper_file.get("n","旧版片段")),"旧版片段",[_paper_file.get("d","")],"",PackedStringArray(),"","facePaper",{},_done)
		return
	cancel()
	finished.emit()

func cancel() -> void:
	if not on: return
	if _reading_paper and is_instance_valid(ui): ui.hide_ending()
	_reading_paper = false
	on = false
	if is_instance_valid(cut): cut.cancel()
	if is_instance_valid(death): death.finish()
	if is_instance_valid(audio): audio.stop_all()
	if is_instance_valid(_film): _film.hide()
	if is_instance_valid(_skip): _skip.hide()
	if is_instance_valid(player) and is_instance_valid(player.camera) and player.camera.current:
		if is_instance_valid(_previous_camera) and _previous_camera.is_inside_tree(): _previous_camera.make_current()
		else: player.camera.clear_current(false)
	_previous_camera = null
	if is_instance_valid(ui):
		ui.cut_mode(false)
		ui.cut_caption("")
		ui.cut_flash(0)
		ui.cut_fade(0)
		ui.hide_death()
		ui.set_normal_world(0)
		if ui._mode=="replay" and not _previous_mode.is_empty(): ui.set_mode(_previous_mode)
	_previous_mode = ""
