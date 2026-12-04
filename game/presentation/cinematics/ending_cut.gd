class_name EndingCut
extends Node
## Skippable local cameras for earned endings and the playable driving introduction.
## The caller owns scoring and progress. Every temporary camera, actor and light is
## released on completion or cancellation, including when leaving a cooperative room.

signal finished(skipped: bool)

const ClassroomScene := preload("res://game/presentation/cinematics/ending_classroom.gd")
const DEFS := {
	"face": {"dur":14.0,"outdoor":true}, "car": {"dur":10.0,"outdoor":false}, "car_tail": {"dur":9.0,"outdoor":false},
	"portal": {"dur":14.0,"outdoor":false}, "cyber": {"dur":19.0,"outdoor":false}, "dismissal": {"dur":21.0,"outdoor":false},
	"international": {"dur":23.0,"outdoor":true}, "false_normal": {"dur":11.0,"outdoor":false}, "beast": {"dur":12.0,"outdoor":false},
	"knife": {"dur":16.0,"outdoor":false}, "inception": {"dur":20.0,"outdoor":false}}
const STAGED := ["false_normal", "inception","knife","dismissal","portal","cyber","car","car_tail"]
const PAPER_REVIEW := "paper_review"
const PAPER_SECONDS := 6.0

var on := false
var kind := ""
var k := 0.0
var cam: Camera3D
var _ui: GameUI
var _player: PlayerController
var _root: Node3D
var _dur := 10.0
var _g := Vector3.ZERO
var _lamp: MeshInstance3D
var _figs: Array = []
var _beeped := false
var _paper_exit := false
var _on_beep: Callable
var _campus: Dictionary = {}
var _lit := false                   # blocks are shaded by the stage's ambient light (the cyber interiors)
var _stage_env: Environment
var _dis_gate := Vector3.ZERO
var _dis_teach := Transform3D.IDENTITY
var _campus_env: Environment
var _campus_light: CampusLighting
var _cy_facade := Transform3D.IDENTITY
var _cy_monitor: Dictionary = {}
var _car_switch: Callable          # the app's world switch for the car intro (garage -> outside the gate)
var _car_tsec := 0.0
var _car_live := false
var _car_switched := false
var _car_p := Vector3.ZERO
var _car_f := Vector3.FORWARD
var _car_gate := Vector3.ZERO
var _car_figs: Array = []
var _device: PortalDevice          # the portal rig in the real lab (the staged fallback has plain blocks instead)
var _device_at := Vector3.ZERO
var _last_kk := 0.0
var audio: AudioFx  ## set by the caller before begin(); the scenes' own sounds (engine, hum, the gate's second click, the cyber ending bed)
var _world: Node3D
var _world_was_visible := true
var _school: CampusResident
var _school_was_visible := true
var _how := "exam"
var _st: Array = []
var _walk: Array = []
var _list: Node3D
var _pass: Node3D
var _pass2: Node3D
var _speakers: Array = []
var _students: Array = []
var _line: Array = []
var _walkers: Array = []
var _dis_model_props: Array[Node3D] = []
var _windows: Array = []
var _ledger: Label3D
var _dis_said := {}
var _leds: Array = []
var _beam: MeshInstance3D
var _thing: Node3D
var _log: CutScreen
var _arch: CutScreen
var _lamps: Node3D
var _tall: OtherworldFigure
var _sky: MeshInstance3D
var _sky_mat: StandardMaterial3D
var _log_n := -1
var _arch_n := -1
var _flash: ColorRect
var _beast: BeastScene
var _knife: KnifeScene
var _inception: InceptionScene
var _frame_delta := 0.0
var _normal_before := 0.0
var _cut_clock := 700.0
var _live_lighting: CampusLighting
var _replacement: StudentAvatar
var _replacement_arm: Dictionary = {}
var _paper_room: Node3D
var _paper_sample := ""
var _character := StudentCast.DEFAULT
var _wake: RealityWake
var _reduced := false
var _keep_frame := false
var _saved_frame := false
var _film_env: Environment
var _events := {}
var _wing: Node3D
var _window_figures: Array[Node3D] = []
var _portal_borrowed: Node3D
var _false_room: ClassroomScene
var _false_teacher: StudentAvatar
var _tail: CarTailScene
var _beast_campus: Node3D
var _room_models: Dictionary = {}
var _portal_figures: Node3D



static func has(id: String) -> bool:
	return DEFS.has(id)


## Whether the scene needs the player to be in the campus outdoors (a gate of the real world).
static func needs_outdoor(id: String) -> bool:
	return bool(DEFS.get(id, {}).get("outdoor", true))


## The four stages of 《外国语学生》 by time: 0–4, 4–9, 9–15, 15–20 s.
static func intl_stage(t: float) -> int:
	return 0 if t < 5.0 else (1 if t < 10.0 else (2 if t < 15.0 else 3))


static func intl_edge(t: float) -> float:
	var edge := 0.0
	for x: float in [5.0, 10.0, 15.0]:
		edge = maxf(edge, maxf(0.0, 1.0 - absf(t - x) / 0.25))
	return maxf(edge, (t - 19.2) / 0.8 if t > 19.2 else 0.0)


static func intl_caption(stage: int, how: String) -> String:
	match stage:
		0:
			return "「Alle da?」——「On est tous là.」队尾的人回头看了我一眼。" if how == "multilingual" else "队尾的人回头看了我一眼，确认我还在。"
		1:
			return "门卫对着名单点了点头。门里的两个搜查员停住了，没有再往前走。"
		2:
			return "门外的声音很平常。有人把临时接待证递还给我：「Danke.」「Merci.」"
	return "接待证上的学校名字是「武汉大学附属中学」。我一直在这儿上学，名单上却写着「来访」。"


static func ease_k(x: float) -> float:
	return OpeningCut.ease_k(x)


static func phase(kk: float, a: float, b: float) -> float:
	return OpeningCut.phase(kk, a, b)


## A gate of the campus plan in scene coordinates (cutW2S).
static func gate_scene(campus: Dictionary, key: String) -> Vector3:
	var s := CampusGeometry.to_scene(null, CampusGeometry.gate_center(campus, key))
	return Vector3(s.x, 0.0, s.y)


## Lamp colour at the progress (face): red until 0.16, then green.
static func face_lamp(kk: float) -> Color:
	return Color("#61d693") if kk > 0.16 else Color("#d23a2e")


## Black fade at the progress (face).
static func face_fade(kk: float) -> float:
	if kk < 0.3:
		return (kk - 0.24) / 0.06 if kk > 0.24 else 0.0
	if kk < 0.36:
		return 1.0 - (kk - 0.3) / 0.06
	return (kk - 0.9) / 0.1 if kk > 0.9 else 0.0


func begin(id: String, world: Node3D, campus: Dictionary, player: PlayerController, ui: GameUI, on_beep: Callable = Callable(), opts: Dictionary = {}) -> void:
	kind = id
	ui.cut_mode(true)
	_campus = campus
	_how = String(opts.get("how", "exam"))
	_reduced = bool(opts.get("reduce_flash",ui.reduce_motion))
	_keep_frame = bool(opts.get("card_backdrop",false))
	_ui = ui
	_normal_before = ui.scene_post().world_normal
	_cut_clock = float(opts.get("tsec",700.0))
	_live_lighting = world.lighting if world is CampusWorld else null
	_player = player
	_on_beep = on_beep
	_dur = PAPER_SECONDS if id == PAPER_REVIEW else float(DEFS[id]["dur"])
	k = 0.0
	_paper_exit = opts.get("paper_exit", false)
	_beeped = _paper_exit
	on = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Node3D.new()
	_root.name = "EndingProps"
	_world = world
	_world_was_visible = world.visible
	_school = world.get_parent() as CampusResident
	if _school != null: _school_was_visible = _school.visible
	# 《门》 plays in the real lab with the real rig when the player is there (the ending only starts there).
	var live_portal := id == "portal" and String(world.get("scene_id")) == "lab1"
	# 《闸门》片头 starts in the real garage (the world stays) and switches to the real outside of the gate halfway.
	_car_live = id == "car" and opts.has("switch") and String(world.get("scene_id")) != "out"
	if _car_live:
		_car_switch = opts["switch"]
		_car_tsec = float(opts.get("tsec", 0.0))
		add_child(_root)
	elif (STAGED.has(id) and not live_portal) or id == PAPER_REVIEW:
		# Its own stages far from the real scene: the world is hidden meanwhile.
		_how = String(opts.get("how", "exam"))
		_set_world_visible(false)
		add_child(_root)
		var env := WorldEnvironment.new()
		env.environment = Environment.new()
		env.environment.background_mode = Environment.BG_COLOR
		env.environment.background_color = Color(0.23, 0.25, 0.27)
		_stage_env = env.environment
		if id == "cyber":
			# The interiors are lit by an ambient level the storyboard sets per stage (the old lightState hook), with fog.
			env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.environment.ambient_light_color = Color(0.9, 0.95, 0.95)
			env.environment.fog_enabled = true
			env.environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		elif id in ["international", "knife"]:
			env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.environment.ambient_light_color = Color("#e2e6dd")
			env.environment.ambient_light_energy = .8 if id == "international" else .42
		_root.add_child(env)
	else:
		world.add_child(_root)
	cam = Camera3D.new()
	cam.name = "EndingCamera"
	cam.fov = player.camera.fov
	cam.near = player.camera.near
	cam.far = player.camera.far
	_root.add_child(cam)
	cam.current = true
	var evidence: Dictionary = opts.get("evidence", {})
	var character := StudentCast.resolve(opts.get("character"))
	_character = character
	_paper_sample = String(evidence.get("sample", ""))
	if id == PAPER_REVIEW or _paper_sample in ["甲", "乙"]:
		_setup_paper_review()
	if id == PAPER_REVIEW:
		_apply_paper_review(0.0)
		return
	if id == "false_normal":
		_setup_false_normal(character)
		_apply(0)
		return
	if id=="inception":
		_inception=InceptionScene.new()
		_root.add_child(_inception)
		_inception.begin()
		_apply(0)
		return
	if id=="knife":
		cam.environment = _stage_env
		_knife=KnifeScene.new()
		_root.add_child(_knife)
		_knife.begin()
		_apply(0)
		return
	if id == "beast":
		_beast = BeastScene.new()
		_root.add_child(_beast)
		_beast.begin(CampusData.layout("teach1"))
		_apply(0.0)
		return
	if id == "car_tail":
		_set_world_visible(true)
		_tail = CarTailScene.new()
		_root.add_child(_tail)
		_tail.begin(gate_scene(campus,"n"),world,_character)
		snd("scene.engine")
		_apply(0)
		return
	if id == "car":
		snd("scene.engine")
		if _car_live:
			_setup_live_car(world, player)
		else:
			_setup_car()
		_ui.cut_fade(0.0)
		_apply(0.0)
		return
	if id == "cyber":
		# Ambient out, the ending's own bed in (faded when the scene ends).
		if audio != null and is_instance_valid(audio):
			audio.duck(_dur)
		snd("scene.cyberEnd")
		_setup_cyber()
		_ui.cut_fade(0.0)
		_apply(0.0)
		return
	if id == "portal":
		snd("scene.hum")
		if live_portal:
			_setup_live_portal(world)
		else:
			_setup_portal()
		_ui.cut_fade(0.0)
		_apply(0.0)
		return
	if id == "dismissal":
		_setup_dis(character)
		_ui.cut_fade(0.0)
		_apply(0.0)
		return
	if id == "international":
		_setup_intl(character)
		_ui.cut_fade(0.0)
		_apply(0.0)
		return
	_g = gate_scene(campus, "w")
	if _paper_exit and id == "face": _g.z -= RollcallCard.EXIT_NORTH * CampusGeometry.U2M
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 0.12
	_lamp = MeshInstance3D.new()
	_lamp.mesh = box
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = face_lamp(0.0)
	RenderMaterials.set_override(_lamp, m)
	_lamp.position = _g + Vector3(0.4, 1.15, 0.9)
	_root.add_child(_lamp)
	var reader := preload("res://game/presentation/world/campus/west_gate_reader.tscn").instantiate() as Node3D
	reader.name = "ElectronicGate"
	reader.position = _g
	(reader.get_node("Reader/Display") as Label3D).text = "西小门\n电子通行"
	_root.add_child(reader)
	_lamp.position = _g+Vector3(.145,1.26,-1.14)
	_lamp.scale = Vector3(.34,.55,.9)
	RealityWake.ink_box(_root,Vector3(2.8,.09,32),_g+Vector3(-3.6,-.065,0),Color("#858781"))
	RealityWake.ink_box(_root,Vector3(6,.06,32),_g+Vector3(-8.0,-.10,0),Color("#535858"))
	RealityWake.ink_box(_root,Vector3(.12,.14,32),_g+Vector3(-5.05,-.04,0),Color("#858780"))
	for i in 6:
		RealityWake.ink_box(_root,Vector3(.10,.006,1.6),_g+Vector3(-8,-.065,i*5-13),Color("#b3ae91"))
	_wing = Node3D.new()
	_wing.position = _g + Vector3(.02,.69,-.72)
	_root.add_child(_wing)
	RealityWake.ink_box(_wing,Vector3(.07,.55,.72),Vector3(0,0,.36),Color("#536d66"))
	var facade := DayBanner.facade(CampusData.layout("out"))
	for floor_index in 5:
		for window_index in 6:
			var silhouette := MultiMeshInstance3D.new()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			var body := CapsuleMesh.new()
			body.radius = .18
			body.height = 1.22
			body.radial_segments = 8
			body.rings = 2
			mm.mesh = body
			mm.instance_count = 2
			for j in 2:
				mm.set_instance_transform(j,Transform3D(Basis.IDENTITY,Vector3(j*.46,0,0)))
			silhouette.multimesh = mm
			var dark := StandardMaterial3D.new()
			dark.albedo_color = Color("#272c2c")
			RenderMaterials.set_override(silhouette,dark)
			silhouette.transform = facade.translated_local(Vector3((window_index-2.5)*3.1,1.9+floor_index*3.2,.06))
			_root.add_child(silhouette)
			_window_figures.append(silhouette)
	for i in 15:
		var f := OtherworldFigure.make("person", null, i)
		f.scale = Vector3.ONE * (0.96 + float(i % 4) * 0.03)
		f.position = _g + Vector3(2.0 + floorf(float(i) / 5.0) * 1.25, 0.0, float(i % 5 - 2) * 1.15 + float(int(floorf(float(i) / 5.0)) % 2) * 0.5)
		f.visible = false
		_root.add_child(f)
		_figs.append(f)
	_ui.cut_fade(0.0)
	_apply(0.0)


## A sound of the scene; silent without audio attached (tests, headless).
func snd(sound_id: String, opts: Dictionary = {}) -> void:
	if audio != null and is_instance_valid(audio):
		var request := opts.duplicate()
		request["owner"] = "ending_%s"%get_instance_id()
		audio.play(sound_id,request)


func _look(from: Vector3, to: Vector3) -> void:
	from = _root.to_global(from)
	to = _root.to_global(to)
	if _sky != null:
		_sky.global_position = from
	cam.global_position = from
	if from.distance_to(to) > 0.01:
		cam.look_at(to, Vector3.UP)


func _set_world_visible(value: bool) -> void:
	_world.visible = value
	if is_instance_valid(_school): _school.visible = value


func _cue(key: String, id: String, gain := .6) -> void:
	if _events.has(key): return
	_events[key] = true
	snd(id,{"k":gain})


func _apply(kk: float) -> void:
	var seconds := kk * _dur
	if RealityWake.ROUTES.has(kind):
		var lead := _dur - RealityWake.SECONDS
		if seconds >= lead:
			if not is_instance_valid(_wake):
				_film_env = cam.environment
				_wake = RealityWake.new()
				_wake.name = "RealityWake"
				_root.add_child(_wake)
				_wake.position = Vector3(0, -240, 0)
				_wake.begin(kind,_character,snd)
				if is_instance_valid(audio):
					audio.stop_owned("ending_%s"%get_instance_id())
					audio.duck(RealityWake.SECONDS)
			_wake.show()
			_wake.apply(seconds-lead,cam,_ui)
			_capture_card_frame(seconds)
			return
		if is_instance_valid(_wake):
			_wake.hide()
			cam.environment = _film_env
		kk = seconds / lead
	_capture_card_frame(seconds)
	if kind == "car_tail":
		_tail.apply(seconds,cam,_ui)
		if seconds > 2:
			_cue("wiper","scene.wiper")
			_cue("bird","campus.bird",.36)
		return
	if kind == PAPER_REVIEW:
		_apply_paper_review(kk)
		return
	if kind == "false_normal":
		_apply_false_normal(kk)
		return
	if kind=="inception":
		var frame:=_inception.apply(kk,cam,_frame_delta)
		_ui.cut_fade(frame["fade"])
		if frame.has("caption"): _ui.cut_caption(frame["caption"])
		return
	if kind=="knife":
		var frame := _knife.apply(kk,cam)
		if seconds >= 11.0: _cue("class_bell","event.bellStart")
		_ui.cut_fade(frame["fade"])
		if frame.has("caption"): _ui.cut_caption(frame["caption"])
		return
	var norm := _normal_before
	if kind=="beast":
		norm = smoothstep(9.0,11.6,seconds) if seconds >= 9.0 else 0.35 * smoothstep(4.5,8.5,seconds)
	elif kind=="portal":
		norm=phase(kk,.6,.95)
	elif kind=="cyber":
		norm=phase(kk*16.0,11.4,13.8)
	elif kind == "dismissal":
		norm = 1.0 if dis_stage(kk * 18.0) == 3 else 0.0
	_ui.set_normal_world(norm)
	if kind in ["beast","portal"] and is_instance_valid(_live_lighting):
		_live_lighting.world_normal=norm
		_live_lighting.update(0,_cut_clock,cam)
		_ui.scene_post().parameter("exposure",_live_lighting.post_exposure)
	if kind == "beast":
		if seconds >= 9.0:
			if not is_instance_valid(_beast_campus):
				_beast_campus = CampusData.instantiate_model("out")
				if _beast_campus != null:
					_root.add_child(_beast_campus)
					_beast_campus.position.y = -380
			var facade := DayBanner.facade(CampusData.layout("out")).translated(Vector3.DOWN*380)
			_look(facade*Vector3(0,1.65,5),facade*Vector3(sin((seconds-9)*.28)*12,2.4,38))
			_ui.cut_fade(maxf(1-smoothstep(9.0,9.45,seconds),smoothstep(11.55,12.0,seconds)))
			_cue("outside","campus.bird",.62)
			return
		if seconds < .6 and not _events.has("still"):
			_events["still"] = true
			if is_instance_valid(audio): audio.duck(.6)
		elif seconds >= 3.6:
			_cue("run","dread.run")
			_cue("breath","threat.breath",.44)
		var state := _beast.apply(seconds/9.0,cam,_player.view_motion.shake_enabled)
		_ui.cut_fade(state["fade"])
		return
	if kind == "international":
		_apply_intl(kk)
		return
	if kind == "dismissal":
		_apply_dis(kk)
		return
	if kind == "portal":
		_apply_portal(kk)
		return
	if kind == "cyber":
		_apply_cyber(kk)
		return
	if kind == "car":
		_apply_car(kk)
		return
	_apply_face(seconds)


func _apply_face(t: float) -> void:
	var green := _paper_exit or t >= 1.26
	(_lamp.material_override as StandardMaterial3D).albedo_color = face_lamp(.5 if green else 0.0)
	_wing.rotation.y = -PI/2*smoothstep(1.26,1.92,t)
	if green and not _beeped:
		_beeped = true
		snd("scene.gateBeep")
		if _on_beep.is_valid(): _on_beep.call()
	var cross := smoothstep(1.85,4.5,t)
	var from := _g + Vector3(lerpf(1.35,-2.6,cross)-smoothstep(5.8,9.5,t)*1.3,1.49,lerpf(-.94,.05,cross))
	var turn := (PI-.35*smoothstep(1.85,3.25,t))*(1.0-smoothstep(4.5,5.7,t))
	var look := from + Vector3(cos(turn)*5,-.04-.58*smoothstep(2,3.25,t)*(1-smoothstep(4.25,5.45,t)),sin(turn)*5)
	_look(from,(_lamp.position if t < 1.85 else look).lerp(look,smoothstep(.8,2.4,t)))
	for i in _figs.size():
		var f: OtherworldFigure = _figs[i]
		f.visible = t > 4.65+i*.17 and t < 10.82-i*.046
		f.rotation.y = atan2(f.position.x-from.x,f.position.z-from.z)
		f.face.rotation.z = .075*sin(i*1.71+.4)
	for fig in _window_figures: fig.visible = t >= 5 and t < 10.65
	if t >= 2: _cue("street","campus.car",.47)
	if t > 9.5:
		if cam.environment == null and is_instance_valid(_live_lighting):
			cam.environment = _live_lighting.env.duplicate()
		if cam.environment:
			cam.environment.fog_enabled = true
			cam.environment.fog_density = lerpf(.012,.18,smoothstep(9.5,11,t))
	_ui.cut_fade(smoothstep(10.65,11,t))


func _capture_card_frame(seconds: float) -> void:
	if _saved_frame or not _keep_frame or seconds < _dur-.70 or DisplayServer.get_name() == "headless": return
	_saved_frame = true
	var texture := get_viewport().get_texture()
	if texture == null: return
	var frame := texture.get_image()
	if frame == null or frame.is_empty(): return
	if frame.get_width() > 960:
		frame.resize(960,maxi(1,roundi(960.0*frame.get_height()/frame.get_width())),Image.INTERPOLATE_BILINEAR)
	var card_id := kind
	if kind == "car_tail": card_id = "car"
	elif kind == PAPER_REVIEW: card_id = "facePaper" if _paper_exit else "face"
	_ui.set_card_frame(card_id,ImageTexture.create_from_image(frame))


func _process(delta: float) -> void:
	tick(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not on:
		return
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		end(true)
		get_viewport().set_input_as_handled()


func tick(delta: float) -> void:
	if not on:
		return
	if not is_instance_valid(_root) or not _root.is_inside_tree() or not is_instance_valid(cam) or not cam.is_inside_tree():
		cancel()
		return
	k += delta / _dur
	_frame_delta = delta
	if k >= 1.0:
		var paper_progress := (k - 1.0) * _dur / PAPER_SECONDS
		if _paper_room != null and kind != PAPER_REVIEW and paper_progress < 1.0:
			_apply_paper_review(paper_progress)
		else:
			end(false)
		return
	_apply(k)


func end(skipped: bool) -> void:
	if not on: return
	if kind == "inception" and _keep_frame:
		_ui.remember_card_top(_inception.top_d.rotation.y,cam.fov)
	if _keep_frame and not _saved_frame and DisplayServer.get_name() != "headless":
		# Even a skipped film leaves its own last shot under the card. Render once before
		# restoring the gameplay camera; no delayed callback may cross a run boundary.
		_keep_frame = false
		_apply(1.0-.78/_dur)
		_ui.cut_fade(0)
		_ui.cut_flash(0)
		_ui.cut_caption("")
		RenderingServer.force_draw(false)
		_keep_frame = true
		_capture_card_frame(_dur)
	_finish(skipped,true)


## Leaving a run is not completing or skipping its ending. Do not call the old continuation.
func cancel() -> void:
	_finish(true, false)


func _finish(skipped: bool, notify: bool) -> void:
	if not on:
		return
	on = false
	if is_instance_valid(_ui):
		_ui.set_normal_world(_normal_before)
		if is_instance_valid(_live_lighting) and _live_lighting.is_inside_tree():
			_live_lighting.world_normal=_normal_before
			_live_lighting.update(0,_cut_clock,_player.camera if is_instance_valid(_player) else null)
			_ui.scene_post().parameter("exposure",_live_lighting.post_exposure)
		_ui.cut_mode(false)
		_ui.cut_caption("")
		_ui.cut_flash(0.0)
		_ui.cut_fade(0.0)
	if is_instance_valid(audio): audio.stop_owned("ending_%s"%get_instance_id())
	if (STAGED.has(kind) or _paper_room != null) and is_instance_valid(_world):
		_world.visible = _world_was_visible
	for prop in _dis_model_props:
		if is_instance_valid(prop): prop.show()
	_dis_model_props.clear()
	if is_instance_valid(_school): _school.visible = _school_was_visible
	if is_instance_valid(_portal_borrowed): _portal_borrowed.show()
	if is_instance_valid(_player) and is_instance_valid(_player.camera):
		_player.camera.current = true
	if is_instance_valid(_root):
		_root.queue_free()
	if notify:
		finished.emit(skipped)


# ---- 《外国语学生》 ----

func _box(g: Node3D, w: float, h: float, d: float, c: Color, x: float, y: float, z: float, glow: bool = false) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, h, d)
	m.mesh = bm
	var mat := StandardMaterial3D.new()
	# The scenes lit by the stage's ambient (the cyber interiors) get shaded blocks; lamps and everything else stay flat.
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if (glow or not _lit) else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.albedo_color = c
	mat.disable_fog = glow or not _lit
	RenderMaterials.set_override(m, mat)
	m.position = Vector3(x, y, z)
	g.add_child(m)


func _student(stage: Node3D, character: String, at: Vector3, yaw: float = 0.0) -> StudentAvatar:
	var actor := StudentAvatar.new()
	stage.add_child(actor)
	actor.dress(character)
	actor.position = at
	actor.rotation.y = yaw
	actor.advance("idle", 0.0)
	return actor


func _other(stage: Node3D, role: String, at: Vector3, yaw: float = 0.0, variant: int = 0) -> OtherworldFigure:
	var actor := OtherworldFigure.make(role, null, variant)
	actor.position = at
	actor.rotation.y = yaw
	stage.add_child(actor)
	return actor


## A small paper card: a coloured head strip with the title and lines under it.
func _card(lines: Array) -> Node3D:
	var n := Node3D.new()
	var canvas := _screen(n,"reception",464,286,Vector2(.34,.21),Vector3.ZERO)
	canvas.show_pass(lines)
	return n


func _setup_intl(character: String) -> void:
	var gate := gate_scene(_campus,"n")
	RealityWake.ink_box(_root,Vector3(31,.09,6),gate+Vector3(0,-.12,-6),Color("#68706f"))
	RealityWake.ink_box(_root,Vector3(31,.12,2),gate+Vector3(0,-.055,-2.95),Color("#9c988b"))
	for offset in [-3.8,3.8]:
		RealityWake.ink_box(_root,Vector3(.47,2.68,.51),gate+Vector3(offset,1.34,0),Color("#9c9c8d"))
	var gate_sign := _label("北 门",.13,Color("#2e3c39"))
	gate_sign.position = gate+Vector3(3.8,1.98,.27)
	_root.add_child(gate_sign)
	var visitors := StudentCast.IDS.filter(func(id: String) -> bool: return id != character)
	for i in 4:
		var g := Node3D.new()
		g.position = gate_scene(_campus,"n") + Vector3(0,0,[0,0,-4,-4][i])
		_root.add_child(g)
		_st.append(g)
	var a: Node3D = _st[0]
	for i in 4:
		_walk.append(_student(a, visitors[i % visitors.size()], Vector3(0.5 - float(i % 2), 0, 2.0 + float(i) * 1.2)))
	var b: Node3D = _st[1]
	var guard := StudentAvatar.new()
	b.add_child(guard)
	guard.dress_teacher()
	guard.position = Vector3(3.0, 0.0, -0.6)
	guard.rotation.y = PI / 2.0
	guard.advance("read", .3)
	_other(b, "patroller", Vector3(-1.2, 0.0, 4.5))
	_other(b, "patroller", Vector3(1.4, 0.0, 5.2))
	_list = _card(["接待名单", "国际交流团 · 4 人", "接待学生 · 1 人"])
	_list.position = Vector3(2.6, 1.2, -0.5)
	_list.rotation.y = -0.4
	b.add_child(_list)
	var c: Node3D = _st[2]
	for i in 4:
		_student(c, visitors[i % visitors.size()], Vector3(-1.6 + float(i), 0.0, -2.0 - float(i % 2) * 0.6),
			PI * (1.8 if i % 2 == 1 else 2.2))
	_pass = _card(["临时接待证", "高二（二）班", "有效期：今天"])
	_pass.position = Vector3(0.1, 1.25, -0.9)
	c.add_child(_pass)
	var e: Node3D = _st[3]
	_pass2 = _card(["临时接待证 · 来访", "武汉大学附属中学", "高中 · 高二（二）班"])
	_pass2.position = Vector3(0.0, 1.3, -0.5)
	_pass2.scale = Vector3.ONE * 1.6
	e.add_child(_pass2)


func _apply_intl(kk: float) -> void:
	var t := kk * 20.0
	var s := intl_stage(t)
	for i in _st.size():
		(_st[i] as Node3D).visible = i == s
	var base: Vector3 = _st[s].position
	var cap := intl_caption(s, _how)
	_ui.cut_caption(cap)
	if s == 0:
		var u := t / 5.0
		for i in _walk.size():
			var visitor: StudentAvatar = _walk[i]
			visitor.position.z = 2.0 + float(i) * 1.2 - u * 6.0
			FigureGait.sample_clip(visitor.animation, "walk", t + float(i) * .18)
		var tail := _walk.back() as StudentAvatar
		var turn := phase(t, .9, 1.25) * (1.0 - phase(t, 2.05, 2.45))
		if tail.skeleton != null:
			var head := tail.skeleton.find_bone(&"Head")
			if head >= 0:
				var pose := tail.skeleton.get_bone_pose_rotation(head)
				tail.skeleton.set_bone_pose_rotation(head, pose * Quaternion(Vector3.UP, 1.25 * turn))
		_look(base+Vector3(.6,1.6,7.5-u*3),base+Vector3(0,1.2,-3))
		_cue("visitors","dread.whisper",.20)
	elif s == 1:
		_look(base+Vector3(2.24,1.52,.10),base+_list.position)
		_cue("list","scene.page")
		_list.rotation.y = -0.4 + 0.1 * sin(t * 2.0)
	elif s == 2:
		var v := (t-10.0)/5.0
		_look(base+Vector3(.17,1.45,.03-v*.16),base+_pass.position)
		_cue("street","campus.car",.36)
		_pass.position.z = -0.9 + 0.5 * minf(1.0, v * 1.5)
	else:
		_look(base+Vector3(0,1.5,.15),base+_pass2.position+Vector3.UP*smoothstep(17.7,19.4,t)*1.2)
		_cue("shoulder","scene.page",.25)
	_ui.cut_fade(clampf(intl_edge(t), 0.0, 1.0))


# ---- 《放学》 ----

## The four stages by time (seconds): broadcast room, classroom, stairwell, gate.
static func dis_stage(t: float) -> int:
	return 0 if t < 4.0 else (1 if t < 8.0 else (2 if t < 12.0 else 3))


static func dis_edge(t: float) -> float:
	var edge := 0.0
	for x: float in [4.0, 8.0, 12.0, 15.6]:
		edge = maxf(edge, maxf(0.0, 1.0 - absf(t - x) / 0.12))
	return maxf(edge, (t - 17.4) / 0.6 if t > 17.4 else 0.0)


static func dis_caption(t: float) -> String:
	var s := dis_stage(t)
	if s == 0:
		return "广播：放学。全体同学，从北门离校。\n你的声音从走廊尽头传回来，慢了半拍。"
	if s == 1:
		return "几十把椅子同时往后挪。没有人说话。"
	if s == 2:
		return "走廊尽头的高个子没有动。人流从它身边经过。"
	if t < 15.6:
		return "放学后，我站在北门外。学生三三两两地从我身边走过。"
	return "我回过头。现实中的教学楼一层层熄了灯。"


func _room(g: Node3D, w: float, d: float) -> void:
	_box(g, w, 0.08, d, Color("#414944"), 0, -0.04, 0)
	_box(g, w, 3.0, 0.08, Color("#65706a"), 0, 1.5, -d / 2.0)
	_box(g, 0.08, 3.0, d, Color("#4e5b58"), -w / 2.0, 1.5, 0)


func _setup_false_normal(character: String) -> void:
	_false_room = ClassroomScene.new()
	_false_room.name = "AssimilationClassroom"
	_root.add_child(_false_room)
	_false_room.begin("false_normal",character,snd)
	cam.environment = _false_room.env
	_replacement = _student(_false_room,character,_false_room.seat,PI/2)
	_replacement.name = "SeatedReplacement"
	_replacement.advance("sit",0.0)
	if _replacement.skeleton:
		for bone: String in ["ArmR","ElbowR"]:
			var i := _replacement.skeleton.find_bone(bone)
			if i >= 0: _replacement_arm[i] = _replacement.skeleton.get_bone_pose_rotation(i)
	_false_teacher = StudentAvatar.new()
	_false_room.add_child(_false_teacher)
	_false_teacher.dress_teacher()
	_false_teacher.position = _false_room.seat + Vector3(-2.85,0,-.1)
	_false_teacher.rotation.y = -PI/2
	_false_teacher.advance("read",0)
	var exam := RealityWake.ink_box(_false_teacher,Vector3(.21,.004,.29),Vector3(-.14,1.02,-.29),Color("#e8e1ce"))
	RealityWake.paper_text(exam,"姓 名",Vector3(0,.004,-.065),.023)
	_cue("class","scene.page",.38)
	_cue("birds","campus.bird",.42)


func _apply_false_normal(kk: float) -> void:
	var t := kk*11
	_ui.set_normal_world(1)
	var seat := _false_room.seat
	var door := seat + Vector3(3.42,1.59,2.65)
	var target := _false_teacher.position+Vector3.UP*1.13
	FigureGait.sample_clip(_false_teacher.animation,"read",minf(t,2.5))
	var raise_hand := smoothstep(5.0,6.05,t)
	var i := 0
	for bone: int in _replacement_arm:
		var raised := Quaternion(Vector3.RIGHT,1.31 if i == 0 else 1.56)
		_replacement.skeleton.set_bone_pose_rotation(bone,(_replacement_arm[bone] as Quaternion).slerp(raised,raise_hand))
		i += 1
	if _replacement.skeleton:
		var head := _replacement.skeleton.find_bone("Head")
		if head >= 0:
			_replacement.skeleton.set_bone_pose_rotation(head,Quaternion(Vector3.UP,-1.2*smoothstep(8,9.4,t)))
	_false_room.clock.rotation.z = -.7
	var dial := _false_room.clock.get_parent_node_3d().position
	var clue := smoothstep(9.5,10.35,t)
	_look(door.lerp(dial+Vector3(.86,-.04,.12),clue),target.lerp(seat+Vector3.UP*1.26,smoothstep(3.95,5.65,t)).lerp(dial,clue))
	var caption := ""
	if t >= 2.5 and t < 5: caption = "「%s。」" % OpeningStory.student_name(_character)
	elif t >= 5.4 and t < 7.05: caption = "「到。」"
	elif t >= 7.05 and t < 9.5: caption = "……"
	_ui.cut_caption(caption)
	if t >= 2.55: _cue("roll","dread.call",.36)
	if t >= 5.5: _cue("reply","distant.aah",.19)
	if t >= 9.5 and not _events.has("stopped"):
		_events["stopped"] = true
		if is_instance_valid(audio): audio.stop("scene")
	_ui.cut_fade(maxf(1-smoothstep(0,.47,t),smoothstep(10.55,11,t)))


func _setup_paper_review() -> void:
	_paper_room = Node3D.new()
	_paper_room.name = "NorthGatePaperReview"
	_paper_room.position = Vector3(320, 0, -360)
	_root.add_child(_paper_room)
	_room(_paper_room, 4.8, 4.4)
	_box(_paper_room, 2.56, .13, .91, Color("#ad9479"), 0, .86, -.12)
	_box(_paper_room, 2.42, .77, .76, Color("#796853"), 0, .42, -.12)
	_box(_paper_room, .94, .53, .06, Color("#313d42"), 0, 1.235, -.19)
	if _paper_sample.is_empty():
		for i in 2:
			var receipt := MeshInstance3D.new()
			receipt.mesh = ObservationProps.paper_mesh(true)
			receipt.position = Vector3(-.19+i*.38,1.255,-.15)
			RenderMaterials.set_override(receipt,FigureModel.material(Color("#eee0c4"),true))
			_paper_room.add_child(receipt)
			var source := _label("底 联" if i == 0 else "上 联",.026,Color("#504638"))
			source.position = receipt.position+Vector3(0,0,.015)
			source.outline_size = 0
			_paper_room.add_child(source)
		_paper_room.hide()
		return
	for i in 2:
		var x := -.19 if i == 0 else .19
		var sample := MeshInstance3D.new()
		sample.name = "SampleA" if i == 0 else "SampleB"
		sample.mesh = ObservationProps.paper_mesh(i == 0 and _paper_sample == "甲")
		sample.position = Vector3(x, 1.255, -.15)
		RenderMaterials.set_override(sample, FigureModel.material(Color("#f1e4bf"), true))
		_paper_room.add_child(sample)
		var mark := _label("甲" if i == 0 else "乙", .023, Color("#3c3428"))
		mark.position = sample.position + Vector3(.0, -.016, .004)
		_paper_room.add_child(mark)
	for x: float in [-.474, .474]:
		_box(_paper_room, .019, .55, .23, Color("#7e9695"), x, 1.24, -.10)
	for y: float in [.969, 1.51]:
		_box(_paper_room, .965, .022, .23, Color("#7e9695"), 0, y, -.10)
	var pane := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(.94, .52)
	pane.mesh = quad
	pane.position = Vector3(0, 1.24, .018)
	var glass := FigureModel.material(Color(0.65, 0.82, 0.83, 0.12), true)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	RenderMaterials.set_override(pane, glass)
	_paper_room.add_child(pane)
	_box(_paper_room, .39, .082, .014, Color("#dfd0a7"), .0, 1.50, .034)
	var seal := _label("封存　四·二", .039, Color("#594034"))
	seal.position = Vector3(0, 1.50, .045)
	_paper_room.add_child(seal)
	_box(_paper_room, .32, .15, .022, Color("#d9c8a3"), .65, 1.105, -.024)
	var pairing := _label("配对表　甲", .033, Color("#46362b"))
	pairing.position = Vector3(.65, 1.105, -.009)
	_paper_room.add_child(pairing)
	var sign := _label("北门岗亭", 0.12, Color("#e7e2ca"))
	sign.position = Vector3(0, 1.94, -2.14)
	_paper_room.add_child(sign)
	_paper_room.hide()


func _apply_paper_review(progress: float) -> void:
	if _root.get_parent() == _world: _root.reparent(self)
	_set_world_visible(false)
	_paper_room.show()
	if is_instance_valid(_stage_env): cam.environment = _stage_env
	_ui.set_normal_world(1)
	var at := _paper_room.position
	if _paper_sample.is_empty():
		_look(at+Vector3(.03,1.29,.48),at+Vector3(0,1.26,-.15))
		_ui.cut_caption("西小门咬过一张底联。" if progress < .52 else "醒来后，现实中的上联也在同一处缺了个半圆。")
		_ui.cut_fade(maxf(1-phase(progress,0,.09),phase(progress,.92,1)))
		return
	var lean := phase(progress, .10, .62)
	_look(at + Vector3(.75, 1.69, 1.79).lerp(Vector3(.17, 1.44, 1.04), lean), at + Vector3(.13, 1.25, -.12))
	if progress < .40:
		_ui.cut_caption("现实的北门岗亭。封条上是「四·二」，配对表只圈了甲。")
	else:
		_ui.cut_caption("甲纸少了半个圆。乙纸还是整张。" if _paper_sample == "甲" else "两张都完整。刚才缺了一块的乙纸，在现实里连折痕都没有。")
	_ui.cut_fade(maxf(1.0 - phase(progress, 0, .09), phase(progress, .92, 1.0)))


## An exported piece of equipment (tools/export_scenes --only props): feet at the origin, placed as the old Kit.asset did.
func _prop(g: Node3D, prop_name: String, x: float, y: float, z: float, ry: float) -> Node3D:
	var packed := load(("res://assets/campus/%s.glb" % prop_name) if prop_name.contains("/") else ("res://assets/campus/props/%s.glb" % prop_name)) as PackedScene
	if packed == null:
		return null
	var n := packed.instantiate() as Node3D
	n.position = Vector3(x, y, z)
	n.rotation.y = ry
	g.add_child(n)
	return n


## A text screen on a quad (the old screen()): the canvas is redrawn only when its content changes.
func _screen(parent: Node3D, screen_mode: String, w: int, h: int, quad: Vector2, pos: Vector3) -> CutScreen:
	var vp := CutScreen.new()
	vp.setup(screen_mode, w, h)
	parent.add_child(vp)
	var q := QuadMesh.new()
	q.size = quad
	var mi := MeshInstance3D.new()
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = vp.get_texture()
	m.disable_fog = true
	RenderMaterials.set_override(mi, m)
	mi.position = pos
	parent.add_child(mi)
	return vp


func _label(text: String, size: float, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = size / 64.0 * 1.6
	l.modulate = color
	l.shaded = false
	l.double_sided = true
	return l


func _setup_dis(character: String) -> void:
	_stage_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_stage_env.ambient_light_color = Color("#d6dfd8")
	_stage_env.ambient_light_energy = .64
	for i in 4:
		var stage := Node3D.new()
		stage.position = Vector3(0,-110*(i+1),0)
		_root.add_child(stage)
		_st.append(stage)
	var a: Node3D = _st[0]
	var radio := BroadcastProps.new()
	a.add_child(radio)
	radio.build(CampusData.layout("admin2"))
	radio.set_fuse(true)
	var desk := BeastScene.cell(CampusData.layout("admin2"),BroadcastProps.STATION[0],BroadcastProps.STATION[1])
	for i in 5:
		var lamp := RealityWake.ink_box(a,Vector3(.15,.08,.05),desk+Vector3(-1+i*.44,2.13,-.62),Color("#313b34"))
		_speakers.append(lamp)
	var b: Node3D = _st[1]
	var room := CampusData.layout("teach1")
	for row: int in ClassmatesModule.DESK_ROWS:
		for column in [47,49,51,53]:
			var at := BeastScene.cell(room,column,row)+Vector3(.30,0,0)
			var chair := RealityWake.ink_box(b,Vector3(.065,.32,.37),at+Vector3(.19,.66,0),Color("#806849"))
			var seated := _other(b,"sit",at,PI/2,_students.size())
			var standing := _other(b,"person",at,PI/2,_students.size())
			standing.hide()
			_students.append({"seated":seated,"standing":standing,"chair":chair,"base":at})
	var c: Node3D = _st[2]
	for i in 10:
		_line.append(_other(c,"person",Vector3.ZERO,0,i))
	_other(c,"patroller",Vector3(1.85,2.04,-4.4),PI)
	# The last stage is the real campus: the north gate and the front of the teaching building (the world comes back for it).
	var d: Node3D = _st[3]
	_dis_gate = gate_scene(_campus, "n")
	d.position = _dis_gate
	# The gate shot follows the students onto the street beyond the outdoor map.
	_box(d, 64.0, 0.06, 26.0, Color("#585956"), 0.0, -0.05, -13.0)
	_dis_teach = DayBanner.facade(_world.get("layout") as Dictionary if _world != null else {})
	var pupils := StudentCast.IDS.filter(func(id: String) -> bool: return id != character)
	for i in 8:
		_walkers.append(_student(d, pupils[i % pupils.size()], Vector3.ZERO))
	_ledger = _label("北门接送区\n学生请在门内等候", 0.12, Color("#e7e2ca"))
	_ledger.position = _dis_gate + Vector3(-1.3, 1.1, 1.0)
	_ledger.rotation.x = -0.4
	_root.add_child(_ledger)
	for i in 5:
		var w := MeshInstance3D.new()
		var wm := BoxMesh.new()
		wm.size = Vector3(20, 0.5, 0.03)
		w.mesh = wm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color("#aba17c")
		RenderMaterials.set_override(w, mat)
		w.transform = _dis_teach.translated_local(Vector3(0, 2.7 + float(i) * 3.2, 0.04))
		w.visible = false
		_root.add_child(w)
		_windows.append(w)
	d.visible = false
	# The camera environment of the real campus (the staged rooms sit in a flat grey one).
	if is_instance_valid(_live_lighting):
		_campus_env = _live_lighting.env
	if is_instance_valid(_school):
		for region: CampusWorld in _school.regions.values():
			_dis_model_props.append_array(region.hide_run_props())
	elif _world is CampusWorld:
		_dis_model_props = (_world as CampusWorld).hide_run_props()


func _apply_dis(kk: float) -> void:
	var t := kk * 18.0
	var s := dis_stage(t)
	for i in _st.size():
		(_st[i] as Node3D).visible = i == s
	var at_gate := s == 3
	var stage: Node3D = _st[s]
	if s < 3 and not _room_models.has(s):
		var source: String = ["admin2","teach1","stair_teach_w"][s]
		var model := CampusData.instantiate_model(source)
		if model != null: stage.add_child(model)
		_room_models[s] = model
	_ui.cut_caption(dis_caption(t))
	if s == 0:
		if not _dis_said.has("radio"):
			_dis_said["radio"] = true
			snd("dread.radio", {"k": 0.4})
		var desk := BeastScene.cell(CampusData.layout("admin2"),BroadcastProps.STATION[0],BroadcastProps.STATION[1])
		_look(stage.position+desk+Vector3(1.18,1.47,1.45),stage.position+desk+Vector3(0,1.1,0))
		if t > 2: _cue("notice","event.dismissal")
		for i in _speakers.size():
			var mat := (_speakers[i] as MeshInstance3D).material_override as StandardMaterial3D
			mat.albedo_color = Color("#8b9d83") if t > 0.25 + float(i) * 0.35 else Color("#313b34")
	elif s == 1:
		if not _dis_said.has("chairs"):
			_dis_said["chairs"] = true
			snd("dread.chair", {"k": 0.6})
		var p := smoothstep(4,8,t)
		var seat := BeastScene.cell(CampusData.layout("teach1"),48,11)
		_look(stage.position+seat+Vector3(5,1.72,3.2),stage.position+seat+Vector3(-1,1.23,0))
		for i in _students.size():
			var o: Dictionary = _students[i]
			var u := maxf(0.0, minf(1.0, (p - float(i) * 0.012) * 3.0))
			var at: Vector3 = o.base
			(o.chair as Node3D).position.x = at.x+.19+u*.26
			var seated: OtherworldFigure = o["seated"]
			var standing: OtherworldFigure = o["standing"]
			seated.visible = u <= .45
			seated.position.x = at.x+u*.26
			standing.visible = not seated.visible
			standing.position.x = at.x + minf(u,.45)*.26 - maxf(0,u-.65)*.8
			if standing.visible: FigureGait.sample_clip(standing.animation, "idle", u)
	elif s == 2:
		var u2 := (t-8.0)/4.0
		_look(stage.position+Vector3(2.2,4.1,4.4),stage.position+Vector3(-.8,1.2,-1.1))
		_cue("stairs","foley.stairs")
		for i in _line.size():
			var f2: OtherworldFigure = _line[i]
			var p2 := fmod(u2 * 0.7 + float(i) * 0.08, 1.0)
			if p2 < 0.5:
				f2.position = Vector3(-1.0, 2.04 * (1.0 - p2 * 2.0), -0.9 + p2 * 6.7)
				f2.rotation.y = PI
			else:
				f2.position = Vector3(1.0, 4.08 - (p2 - 0.5) * 4.08, 2.5 - (p2 - 0.5) * 6.7)
				f2.rotation.y = 0.0
			FigureGait.sample_clip(f2.animation, "walk", p2 * 4.2 / .7)
	else:
		_cue("bell","event.bigBell",.60)
		var v := (t - 12.0) / 6.0
		var g := _dis_gate
		for i in _walkers.size():
			var student: StudentAvatar = _walkers[i]
			var lane := float(i % 3) * 0.68
			var stride := 7.0 + float(i % 5) * 0.6
			student.position = Vector3(4.5 + lane, 0.0, 4.8 - float(i) * 0.9 - v * stride)
			FigureGait.sample_clip(student.animation, "walk", v * stride / 1.25 + float(i) * .21)
		_ledger.visible = true
		if v < 0.6:
			_look(g + Vector3(1.8, 1.65, -7.9 - v * 3.0), g + Vector3(4.5, 1.45, 1.5))
		else:
			_look(_dis_teach * Vector3(0, 8.5, 24.0), _dis_teach * Vector3(0, 8.0, 0))
		for i in _windows.size():
			var w := _windows[i] as MeshInstance3D
			w.visible = v >= 0.6
			(w.material_override as StandardMaterial3D).albedo_color = Color("#050909") if v > 0.68 + float(i) * 0.055 else Color("#aba17c")
		if is_instance_valid(_live_lighting):
			_live_lighting.world_normal = 1.0
			_live_lighting.update(0.0, 17.4 * 60.0, cam)
			_live_lighting.env.fog_density *= 0.35
			_ui.scene_post().parameter("exposure", _live_lighting.post_exposure)
	# Only the last stage is in the real campus.
	if is_instance_valid(_world):
		_set_world_visible(at_gate)
	cam.environment = _campus_env if at_gate else _stage_env
	for w2: MeshInstance3D in _windows:
		w2.visible = w2.visible and s == 3
	_ledger.visible = at_gate
	_ui.cut_fade(clampf(dis_edge(t), 0.0, 1.0))


# ---- 《门》 ----

## The device's state by progress: charge fraction (0..1), door open, entering (0..1).
static func portal_state(kk: float) -> Dictionary:
	return {"charge": clampf(kk / 0.45, 0.0, 1.0), "open": kk >= 0.45, "enter": phase(kk, 0.62, 1.0) if kk >= 0.62 else 0.0}


## The camera path: hesitates (steps back) between 0.5 and 0.7, pushes in from 0.62; the height follows the ring.
static func portal_camera(kk: float, p: Vector3, ring_y: float) -> Dictionary:
	var hes := phase(kk, 0.5, 0.6) * (1.0 - phase(kk, 0.62, 0.7))
	var push := phase(kk, 0.62, 0.98)
	var orbit := (1.0 - phase(kk, 0.0, 0.45)) * 0.9
	var z := lerpf(p.z + 3.4, p.z + 0.05, push) + 0.6 * hes
	var x := p.x + sin(orbit) * 1.2
	return {"from": Vector3(x, lerpf(1.45, ring_y, push), z), "to": Vector3(p.x, ring_y, p.z)}


## The real rig on the lab's bench (the first K tile), the world around it as it is.
func _setup_live_portal(world: Node3D) -> void:
	var spot := PortalDevice.bench_spot(CampusData.layout("lab1"))
	_device_at = Vector3(spot.x, 0.0, spot.y)
	_device = PortalDevice.new()
	_device.build()
	_device.position = _device_at
	_device.set_state("base", 0.0)
	_root.add_child(_device)
	_root.set_meta("ring_y", _device.ring_y)
	_device.self_tick = false                  # the cut drives it by progress
	if world is CampusWorld and is_instance_valid(world._portal_dev) and world._portal_dev.visible:
		_portal_borrowed = world._portal_dev
	if world.has_method("hide_portal"):
		world.call("hide_portal")                # the lab's own rig steps aside for the cut


func _setup_portal() -> void:
	var model := CampusData.instantiate_model("lab1")
	if model != null: _root.add_child(model)
	_setup_live_portal(_root)
	_stage_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_stage_env.ambient_light_color = Color("#becac8")
	_stage_env.ambient_light_energy = .75
	cam.environment = _stage_env


func _apply_portal(kk: float) -> void:
	var t := kk*11
	var progress := .45*smoothstep(0,3,t) if t < 3 else (.45+.17*smoothstep(3,5,t) if t < 8.5 else .62+.38*smoothstep(8.5,11,t))
	var ring_y := float(_root.get_meta("ring_y"))
	_device.set_state("charge" if t < 3 else ("open" if t < 8.5 else "enter"),minf(t/3,1.0) if t<8.5 else smoothstep(8.5,11,t))
	_device.tick(clampf((kk-_last_kk)*11,0,.1))
	_last_kk = kk
	var path := portal_camera(progress,_device_at,ring_y)
	var eye: Vector3 = path["from"]
	var target: Vector3 = path["to"]
	var turn := smoothstep(5,5.9,t)*(1-smoothstep(7.8,8.52,t))
	if turn > 0 and not is_instance_valid(_portal_figures):
		_portal_figures = Node3D.new()
		_root.add_child(_portal_figures)
		for i in 9:
			var pupil := _other(_portal_figures,"sit",_device_at+Vector3(-4.6+i%3*.95,0,3.4+floori(i/3.)*.84),PI/2,i)
			pupil.face.rotation.x = -.28
	var yaw := PI*.83*turn
	var look := (target-eye).rotated(Vector3.UP,yaw)
	_look(eye,eye+look)
	_ui.cut_fade(0)
	_ui.cut_flash(.76*smoothstep(9.65,11,t))
	if t > 9.8: _cue("call","dread.call",.25)


# ---- 《网安仙人》 ----

const CY_LOG := [[0.25, "$ campusctl shutdown --confirm"], [0.75, "stop attendance ............ OK"], [1.35, "stop doors ................. OK"],
	[1.95, "broadcast: 全体同学请注——"], [2.25, "stop observation ........... OK"], [2.75, "stop control ............... OK"]]
const CY_FLICKER := [0.10, 0.08, 0.10, 0.08, 0.10, 0.30, 0.55, 0.08, 0.10, 0.08, 0.10, 0.30]
const CY_B0 := 3.2


## The corridor tube lights: "two short one long" (on / off alternating, seconds), steady after the pattern.
static func cy_flicker_on(t: float) -> bool:
	var x := t - CY_B0
	var on := true
	for d: float in CY_FLICKER:
		if x < d:
			return on
		x -= d
		on = not on
	return true


static func cy_flicker_end() -> float:
	var e := CY_B0
	for d: float in CY_FLICKER:
		e += d
	return e


static func cy_stage(t: float) -> int:
	return 0 if t < 3.2 else (1 if t < 7.2 else (2 if t < 11.2 else 3))


## How many console lines are out at time t.
static func cy_log_lines(t: float) -> int:
	var n := 0
	for l: Array in CY_LOG:
		if t >= float(l[0]):
			n += 1
	return n


## The archive's state: header (7.35), columns (7.6), three rows (7.9 8.6 9.3), three circles (8.25 8.95 9.65), last line (10.25).
static func cy_archive_steps(t: float) -> int:
	var s := 0
	if t >= 7.35:
		s += 1
	if t >= 7.6:
		s += 1
	for r: float in [7.9, 8.6, 9.3, 8.25, 8.95, 9.65, 10.25]:
		if t >= r:
			s += 1
	return s


static func cy_fade(t: float) -> float:
	var f := 0.0
	for b: float in [3.2, 7.2, 11.2]:
		f = maxf(f, 1.0 - absf(t - b) / 0.22)
	if t > 11.2:
		f = maxf(f, 1.0 - clampf((t - 11.2) / 0.5, 0.0, 1.0))
	return clampf(maxf(f, clampf((t - 15.1) / 0.85, 0.0, 1.0)), 0.0, 1.0)


func _cy_archive_text(t: float) -> String:
	var steps := cy_archive_steps(t)
	var out := ""
	if steps >= 1:
		out += "AnthroPrank AI · 安抄派智能　校园试点档案\n控制系统：已终止\n\n"
	if steps >= 2:
		out += "公司报告　　　　　　↔　　　　　　原始记录（扫描件）\n\n"
	var rows := 0
	for r: float in [7.9, 8.6, 9.3]:
		if t >= r:
			rows += 1
	var marks := 0
	for r: float in [8.25, 8.95, 9.65]:
		if t >= r:
			marks += 1
	for i in rows:
		var p: Array = CutScreen.PAIRS[i]
		out += "%s　%s　%s\n%s　　%s　　%s\n\n" % [p[0], "≠" if i < marks else "　", p[2], p[1], "　", p[3]]
	if t >= 10.25:
		out += CutScreen.FIELD_RESULT + ("" if int((t - 10.25) / 0.45) % 2 == 1 else " ▌")
	return out


func _setup_cyber() -> void:
	_lit = true
	var view := cam.get_viewport().get_visible_rect().size
	_cy_monitor = cy_monitor(view.x/view.y)
	for i in 4:
		var g := Node3D.new()
		g.position.x = float(i) * 40.0
		_root.add_child(g)
		_st.append(g)
	_sky = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 70.0
	sm.height = 140.0
	_sky.mesh = sm
	_sky_mat = StandardMaterial3D.new()
	_sky_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sky_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	_sky_mat.disable_fog = true
	_sky_mat.albedo_color = Color(0.02, 0.026, 0.03)
	RenderMaterials.set_override(_sky, _sky_mat)
	_sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(_sky)
	var a: Node3D = _st[0]
	_box(a, 7, 0.1, 11, Color("#3d4446"), 0, -0.05, 0)
	_box(a, 0.12, 3.2, 11, Color("#3c4644"), -3.5, 1.6, 0)
	_box(a, 0.12, 3.2, 11, Color("#3c4644"), 3.5, 1.6, 0)
	_box(a, 7, 3.2, 0.12, Color("#36403e"), 0, 1.6, -5.5)
	_box(a, 7, 0.1, 11, Color("#2a3130"), 0, 3.2, 0)
	for i in 10:
		var side := 1.0 if i % 2 == 1 else -1.0
		var row := float(i / 2)
		_prop(a, "server_rack", side * 1.45, 0.0, -4.0 + row * 1.25, -PI / 2.0 if side > 0.0 else PI / 2.0)
		var rack_leds: Array = []
		for j in 10:
			var led := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.04, 0.035, 0.03)
			led.mesh = bm
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color("#6ff09a")
			RenderMaterials.set_override(led, mat)
			led.position = Vector3(side * (1.45 - 0.42), 1.85 - float(j / 2) * 0.3, -4.0 + row * 1.25 - 0.25 + float(j % 2) * 0.1)
			a.add_child(led)
			rack_leds.append(led)
		_leds.append({"rack": i, "leds": rack_leds, "off": 0.55 + float((i / 2) * 2 + i % 2) * 0.22 * 0.5})
	_prop(a, "server_console", 0.0, 0.0, -4.75, 0.0)
	_prop(a, "speaker_box", 3.38, 2.65, -0.6, -PI / 2.0)       # on the wall, above the racks, where you can see it
	_box(a, 0.9, 0.04, 0.18, Color("#9fb8b8"), -1.2, 3.12, 1.5, true)    # the two emergency lights
	_box(a, 0.9, 0.04, 0.18, Color("#9fb8b8"), 1.2, 3.12, -2.5, true)
	_box(a, 0.25, 0.06, 8.0, Color("#2c3234"), 0, 3.05, -1.0)     # the cable trunking
	for i in range(-3, 4):
		_box(a, 0.02, 0.003, 11.0, Color("#2e3436"), float(i) * 0.6, 0.004, 0.0)   # the raised floor's seams
	for i in range(-9, 10):
		_box(a, 7.0, 0.003, 0.02, Color("#2e3436"), 0.0, 0.004, float(i) * 0.6)
	_log = _screen(a, "log", 1024, 320, Vector2(1.04, 0.325), Vector3(0, 1.45, -4.75 + 0.4))
	var b: Node3D = _st[1]
	_box(b, 3.2, 0.1, 24, Color("#8e9690"), 0, -0.05, -6)
	_box(b, 0.12, 2.3, 24, Color("#b3b8ad"), -1.66, 1.95, -6)
	_box(b, 0.12, 2.3, 24, Color("#b3b8ad"), 1.66, 1.95, -6)
	_box(b, 0.12, 1.2, 24, Color("#5d7267"), -1.65, 0.6, -6)
	_box(b, 0.12, 1.2, 24, Color("#5d7267"), 1.65, 0.6, -6)
	_box(b, 3.2, 0.1, 24, Color("#a9aea4"), 0, 3.12, -6)
	_box(b, 3.2, 3.1, 0.12, Color("#9fa59a"), 0, 1.55, -18)
	for i in 4:
		var dz := 3.0 - float(i) * 6.0
		# The classroom door: leaf, frame (the frame asset is half a metre deep, so it is built here) and the small window.
		_box(b, 0.05, 2.06, 0.92, Color("#6a4b33"), -1.58, 1.03, dz)
		_box(b, 0.07, 0.08, 1.06, Color("#4a3424"), -1.56, 2.1, dz)
		_box(b, 0.07, 2.1, 0.07, Color("#4a3424"), -1.56, 1.05, dz - 0.51)
		_box(b, 0.07, 2.1, 0.07, Color("#4a3424"), -1.56, 1.05, dz + 0.51)
		_box(b, 0.02, 0.36, 0.24, Color("#151a1c"), -1.55, 1.6, dz + 0.18)
		_prop(b, "locker_bank_4", -1.36, 0.0, dz - 2.6, PI / 2.0)
		for wz: float in [dz - 1.5, dz - 4.5]:
			_box(b, 0.02, 1.36, 1.62, Color("#0c1218"), 1.595, 1.64, wz)    # still night outside: a dark pane behind the glass
			_prop(b, "window_in_150", 1.58, 0.0, wz, -PI / 2.0)
	_box(b, 0.32, 0.13, 0.03, Color("#58c27a"), -1.5, 2.55, -17.4, true)           # the exit sign
	_lamps = Node3D.new()
	b.add_child(_lamps)
	for i in 6:
		_box(b, 1.3, 0.06, 0.26, Color("#7c8280"), 0, 3.05, 4.0 - float(i) * 4.0)
		_box(_lamps, 1.2, 0.03, 0.18, Color("#e8f0ea"), 0, 3.01, 4.0 - float(i) * 4.0, true)
	_tall = _other(b, "patroller", Vector3(0, 0, -3), PI)
	var c: Node3D = _st[2]
	_box(c, 6, 0.1, 6, Color("#4e5553"), 0, -0.05, 0)
	_box(c, 6, 3.2, 0.12, Color("#434b49"), 0, 1.6, -1.2)
	_box(c, 0.12, 3.2, 6, Color("#3e4544"), -3, 1.6, 1.8)
	_box(c, 0.12, 3.2, 6, Color("#3e4544"), 3, 1.6, 1.8)
	_box(c, 6, 0.1, 6, Color("#2f3534"), 0, 3.2, 1.8)
	_box(c, 1.3, 0.04, 0.7, Color("#6c5a46"), 0, 0.74, -0.62)               # the desk top and its legs
	for q: Vector2 in [Vector2(-0.6, -0.3), Vector2(0.6, -0.3), Vector2(-0.6, 0.3), Vector2(0.6, 0.3)]:
		_box(c, 0.04, 0.72, 0.04, Color("#3a3f42"), q.x, 0.37, -0.62 + q.y)
	_box(c, 0.44, 0.02, 0.14, Color("#22272a"), -0.05, 0.775, -0.38)       # the keyboard
	_prop(c, "desk_computer", -1.5, 0.0, -0.8, 0.0)
	_prop(c, "desk_computer", 1.5, 0.0, -0.8, 0.0)
	_prop(c, "chair_office", 0.95, 0.0, 0.15, PI * 0.8)
	var sw := float(_cy_monitor["w"])
	var sh := float(_cy_monitor["h"])
	var my := float(_cy_monitor["y"])
	_box(c, sw+.06, sh+.07, 0.035, Color("#14181a"), 0, my, -0.75)
	_box(c, 0.06, my-sh/2-.76, 0.04, Color("#1b2022"), 0, (my-sh/2+.76)/2, -0.79)
	_box(c, 0.26, 0.02, 0.18, Color("#1b2022"), 0, 0.78, -0.77)
	var portrait := bool(_cy_monitor["portrait"])
	_arch = _screen(c, "archive", 768 if portrait else 1280, 1280 if portrait else 768, Vector2(sw,sh), Vector3(0,my,-.75+.019))
	_arch.portrait = portrait
	# The last stage is the real campus at dawn, in front of the teaching building (the world comes back for it).
	_cy_facade = DayBanner.facade(CampusData.layout("out"))
	var lit: Variant = _world.get("lighting")
	if lit is CampusLighting:
		_campus_env = (lit as CampusLighting).env
		_campus_light = lit as CampusLighting

	_lit = false


## The old lightState hook of the ending: ambient, hemisphere and fog per interior stage (the dawn stage uses the world's own light).
func _cy_light(t: float, s: int) -> void:
	if _stage_env == null or s == 3:
		return
	var amb := 0.0
	var hemi := 0.0
	var fog := Color(0.02, 0.026, 0.03)
	var dens := 0.045
	if s == 0:
		var dim := clampf((t - 0.6) / 2.2, 0.0, 1.0)
		amb = 0.22 - 0.1 * dim
		hemi = 0.16 - 0.08 * dim
	elif s == 1:
		var lamp := 1.0 if t >= cy_flicker_end() else (0.95 if cy_flicker_on(t) else 0.22)
		if _reduced and t < cy_flicker_end(): lamp = .70+.18*cos((t-CY_B0)*TAU*3/(cy_flicker_end()-CY_B0))
		amb = 0.17 * lamp
		hemi = 0.12 * lamp
		fog = Color(0.045, 0.05, 0.05)
	else:
		amb = 0.06
		hemi = 0.04
		fog = Color(0.01, 0.012, 0.014)
		dens = 0.07
	_stage_env.ambient_light_energy = (amb + hemi * 0.5) * CampusLighting.ENERGY_AMBIENT * 2.2
	_stage_env.fog_light_color = fog
	_stage_env.fog_density = dens


func _apply_cyber(kk: float) -> void:
	var t := kk * 16.0
	var s := cy_stage(t)
	var ox := float(s) * 40.0
	for i in _st.size():
		(_st[i] as Node3D).visible = i == s
	# Only the last stage is in the real campus; the first three are the lit interiors under a flat dark sky.
	if is_instance_valid(_world):
		_world.visible = s == 3
	cam.environment = _campus_env if s == 3 else _stage_env
	_sky.visible = s != 3
	_cy_light(t, s)
	_ui.cut_fade(cy_fade(t))
	if s == 0:
		for r: Dictionary in _leds:
			var off := float(r["off"])
			if t >= off: _cue("rack%d"%int(r.rack),"scene.fanStop",.26)
			var blink := not _reduced and t > off - 0.09 and t < off - 0.05
			var on := t < off and not blink
			for led: MeshInstance3D in r["leds"]:
				(led.material_override as StandardMaterial3D).albedo_color = Color("#6ff09a") if on else Color("#0e1712")
		_log.show_log(CutScreen.log_lines(t))
		var dolly := phase(kk, 0.0, 0.2)
		_look(Vector3(ox + 0.18, 1.5, 1.6 - 1.7 * dolly), Vector3(ox, 1.3, -4.75))
		_sky_mat.albedo_color = Color(0.02, 0.026, 0.03)
	elif s == 1:
		var on2 := _reduced or cy_flicker_on(t)
		var settled := t >= cy_flicker_end()
		_lamps.visible = on2
		var slump := phase(t, cy_flicker_end() + 0.1, cy_flicker_end() + 1.3)
		_tall.rotation = Vector3(-0.12 * slump, PI, 0.0)
		_tall.position.y = -0.05 * slump
		FigureGait.sample_clip(_tall.animation, "idle", t)
		var go := phase(t, 3.2, 7.2)
		_look(Vector3(ox + 0.35 - 0.15 * go, 1.6, 4.6 - 3.2 * go), Vector3(ox, 1.75 - 0.25 * slump, -3.0))
		var red := 0.32 * (1.0 - phase(t, cy_flicker_end() - 0.2, cy_flicker_end() + 0.6)) * (1.0 if on2 else 0.6)
		_sky_mat.albedo_color = Color(0.03 + red * 0.3, 0.035, 0.036)
		if settled:
			_lamps.visible = true
	elif s == 2:
		_arch.show_archive(t)
		var view := cam.get_viewport().get_visible_rect().size
		var shot := cy_archive_camera(t,view.x/view.y,cam.fov,_cy_monitor)
		_look(shot["eye"]+Vector3(ox,0,0),shot["target"]+Vector3(ox,0,0))
		_sky_mat.albedo_color = Color(0.01, 0.012, 0.014)
	else:
		var rise := phase(t, 11.2, 16.0)
		# Day breaks: sunrise to seven in the morning, the colours come back with the normal light.
		if _campus_light != null:
			_campus_light.world_normal=_ui.scene_post().world_normal
			_campus_light.update(0.0, (6.0 + 1.1 * clampf((t - 11.2) / 4.8, 0.0, 1.0)) * 60.0, cam)
			_ui.scene_post().parameter("exposure",_campus_light.post_exposure)
		_look(_cy_facade * Vector3(2.0*rise,1.5+8.5*rise,7.5+12*rise),_cy_facade*Vector3(0,3.0+9.0*rise,0))


static func cy_monitor(aspect: float) -> Dictionary:
	var portrait := aspect<.8
	return {"portrait":portrait,"w":.372 if portrait else .62,"h":.62 if portrait else .372,"y":1.2 if portrait else 1.05}


static func cy_archive_camera(t: float, aspect: float, fov: float, monitor: Dictionary) -> Dictionary:
	var vf := tan(deg_to_rad(fov)*.5)
	var hf := vf*aspect
	var near_distance := maxf(float(monitor["w"])*.5/(hf*.72),float(monitor["h"])*.5/(vf*.72))
	var push := phase(t,7.2,10.4)
	return {"eye":Vector3(.12*(1-push),float(monitor["y"])+.07*(1-push),-.75+near_distance+1.1*(1-push)),"target":Vector3(0,monitor["y"],-.75)}


# ---- 《闸门》 opening ----

## The headlights: off, flicker twice, then steady; something shows only during the flicker.
static func car_lights(kk: float) -> float:
	if kk < 0.06:
		return 0.0
	if kk < 0.16:
		return 1.0 if sin(kk * 120.0) > 0.0 else 0.2
	return 1.0


static func car_thing_visible(kk: float) -> bool:
	return kk >= .110 and kk < .135


static func car_fade(kk: float) -> float:
	if kk < 0.3:
		return 0.0
	if kk < 0.36:
		return (kk - 0.3) / 0.06
	if kk < 0.42:
		return 1.0 - (kk - 0.36) / 0.06
	return (kk - 0.9) / 0.1 if kk > 0.9 else 0.0


## Headlights in the real garage: the player's spot and facing, the beam on the floor 4.4 m ahead, the thing 6.5 m ahead (cutscene.js car).
func _setup_live_car(world: Node3D, player: PlayerController) -> void:
	_car_p = Vector3(player.global_position.x, world.global_position.y, player.global_position.z)
	var fwd := -player.global_transform.basis.z
	_car_f = Vector3(fwd.x, 0.0, fwd.z).normalized()
	_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.01
	_beam.mesh = cm
	_beam.scale = Vector3(1.3, 1.0, 3.4)
	_beam.position = _car_p + _car_f * 4.4 + Vector3(0, 0.02, 0)
	_beam.rotation.y = atan2(_car_f.x, _car_f.z)
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_color = Color(1.0, 0.9, 0.69, 0.0)
	RenderMaterials.set_override(_beam, bm)
	_root.add_child(_beam)
	_thing = OtherworldFigure.garage_shadow()
	_thing.position = _car_p + _car_f * 6.5
	_thing.rotation.y = atan2(-_car_f.x, -_car_f.z) + PI    # faces the car
	_thing.visible = false
	_root.add_child(_thing)
	_car_gate = gate_scene(_campus, "n")
	for i in 12:
		var f := _other(_root, "person", Vector3.ZERO, 0.0, i)
		f.scale = Vector3.ONE * (1.0 + float(i % 3) * .05)
		f.visible = false
		_car_figs.append(f)
	var lit: Variant = world.get("lighting")
	if lit is CampusLighting:
		_campus_env = (lit as CampusLighting).env
		_campus_light = lit as CampusLighting
	cam.environment = _campus_env


## Halfway: out through the gate. The app switches to the real outdoors; the black figures come out of the gate behind you.
func _car_go_outside() -> void:
	_car_switched = true
	_beam.visible = false
	_thing.visible = false
	var nw: Variant = _car_switch.call()
	if nw is Node3D:
		_world = nw as Node3D
		_world.visible = true
		var lit: Variant = _world.get("lighting")
		if lit is CampusLighting:
			_campus_light = lit as CampusLighting
			_campus_env = _campus_light.env
			_campus_light.update(0.0, _car_tsec, cam)
		cam.environment = _campus_env


func _apply_live_car(kk: float) -> void:
	_ui.cut_fade(clampf(car_fade(kk), 0.0, 1.0))
	if kk < 0.36:
		((_beam.material_override) as StandardMaterial3D).albedo_color = Color(1.0, 0.9, 0.69, 0.2 * (smoothstep(.045,.18,kk) if _reduced else car_lights(kk)))
		_thing.visible = car_thing_visible(kk)
		var sh := sin(kk * 70.0) * 0.012 if kk > 0.16 else 0.0
		_look(_car_p + Vector3(0, 1.15 + sh, 0), _car_p + _car_f * 6.0 + Vector3(0, 1.0, 0))
		return
	if not _car_switched:
		_car_go_outside()
	var t := clampf((kk - 0.36) / 0.64, 0.0, 1.0)
	var g := _car_gate
	var z := lerpf(g.z - 2.0, g.z - 30.0, ease_k(t))
	var sway := sin(kk * 34.0) * 0.025
	var from := Vector3(g.x + sway, 1.25, z)
	_look(from, Vector3(g.x, 1.8, g.z + 24.0))
	for i in _car_figs.size():
		var f: OtherworldFigure = _car_figs[i]
		var side := 1.0 if i % 2 == 1 else -1.0
		var row := float(i / 2)
		var c := clampf((t - 0.12 - float(i) * 0.03) / 0.7, 0.0, 1.0)
		f.visible = c > 0.0
		f.position = Vector3(g.x + side * (0.5 + row * 0.28) * (1.0 - 0.4 * c), 0.0, lerpf(g.z + 3.0, z + 5.0 + row * 1.5, c * 0.92))
		f.rotation.y = atan2(f.position.x - from.x, f.position.z - from.z)
		if f.visible: FigureGait.sample_clip(f.animation, "walk", kk * _dur * 2.2 + i * .16)
	if _campus_env != null:
		_campus_env.fog_density = lerpf(0.012, 0.04, t)


func _setup_car() -> void:
	var a := Node3D.new()
	_root.add_child(a)
	_st.append(a)
	_box(a, 16, 0.05, 30, Color("#2e3234"), 0, 0, 10)
	_box(a, 16, 3.5, 0.2, Color("#3a4042"), 0, 1.75, 16)
	_box(a, 0.2, 3.5, 30, Color("#3a4042"), -8, 1.75, 10)
	_box(a, 0.2, 3.5, 30, Color("#3a4042"), 8, 1.75, 10)
	_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.01
	_beam.mesh = cm
	_beam.scale = Vector3(1.3, 1.0, 3.4)
	_beam.position = Vector3(0, 0.02, 4.4)
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_color = Color(1.0, 0.9, 0.69, 0.0)
	RenderMaterials.set_override(_beam, bm)
	a.add_child(_beam)
	_thing = OtherworldFigure.garage_shadow()
	_thing.position = Vector3(0, 0, 6.5)
	_thing.rotation.y = 0.0          # faces -z, towards the car
	a.add_child(_thing)
	var b := Node3D.new()
	b.position = gate_scene(_campus,"n")
	_root.add_child(b)
	_st.append(b)
	_box(b, 80, 0.05, 120, Color("#3b3e3a"), 0, 0, -20)
	_box(b, 0.6, 3.2, 0.6, Color("#6d6a62"), -2.4, 1.6, 0)
	_box(b, 0.6, 3.2, 0.6, Color("#6d6a62"), 2.4, 1.6, 0)
	_box(b, 5.4, 0.4, 0.6, Color("#6d6a62"), 0, 3.2, 0)
	for i in 12:
		var f := _other(b, "person", Vector3.ZERO, 0.0, i)
		f.scale = Vector3.ONE * (1.0 + float(i % 3) * .05)
		f.visible = false
		_walk.append(f)
	_sky = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 70.0
	sm.height = 140.0
	_sky.mesh = sm
	_sky_mat = StandardMaterial3D.new()
	_sky_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sky_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	_sky_mat.disable_fog = true
	_sky_mat.albedo_color = Color(0.02, 0.025, 0.035)
	RenderMaterials.set_override(_sky, _sky_mat)
	_root.add_child(_sky)


func _apply_car(kk: float) -> void:
	if kk > .43: _cue("pursuit","dread.run",.72)
	if _car_live:
		_apply_live_car(kk)
		return
	var out := kk >= 0.36
	(_st[0] as Node3D).visible = not out
	(_st[1] as Node3D).visible = out
	_ui.cut_fade(clampf(car_fade(kk), 0.0, 1.0))
	if not out:
		var on := smoothstep(.045,.18,kk) if _reduced else car_lights(kk)
		((_beam.material_override) as StandardMaterial3D).albedo_color = Color(1.0, 0.9, 0.69, 0.2 * on)
		_thing.visible = car_thing_visible(kk)
		var sh := sin(kk * 70.0) * 0.012 if kk > 0.16 else 0.0
		_look(Vector3(0, 1.15 + sh, 0), Vector3(0, 1.0, 6))
		_sky_mat.albedo_color = Color(0.02, 0.025, 0.035)
		return
	var t := clampf((kk - 0.36) / 0.64, 0.0, 1.0)
	var gate: Vector3 = _st[1].position
	var z := lerpf(-2.0, -30.0, ease_k(t))
	var sway := sin(kk * 34.0) * 0.025
	var cam_pos := gate+Vector3(sway,1.25,z)
	_look(cam_pos,gate+Vector3(0,1.8,24.0))
	var i := 0
	for f: OtherworldFigure in _walk:
		var side := 1.0 if i % 2 == 1 else -1.0
		var row := float(i / 2)
		var c := clampf((t - 0.12 - float(i) * 0.03) / 0.7, 0.0, 1.0)
		f.visible = c > 0.0
		f.position = Vector3(side * (0.5 + row * 0.28) * (1.0 - 0.4 * c), 0.0, lerpf(3.0, z + 5.0 + row * 1.5, c * 0.92))
		f.rotation.y = atan2(f.position.x+gate.x-cam_pos.x,f.position.z+gate.z-cam_pos.z)
		if f.visible: FigureGait.sample_clip(f.animation, "walk", kk * _dur * 2.2 + i * .16)
		i += 1
	_sky_mat.albedo_color = Color(0.03, 0.035, 0.05)
