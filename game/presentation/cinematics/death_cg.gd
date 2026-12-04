class_name DeathCG
extends DeathStage
## Cause-specific school horror, staged at eye level rather than below the player.
## The persistent source chooses the shot; gameplay rules and saves are untouched.

static var CAUSES: Array = DeathSceneCatalog.SCENES.keys()
static var LENGTH: Dictionary = DeathSceneCatalog.lengths()
const CueSheet := preload("res://game/presentation/cinematics/death_cue_sheet.gd")
const Double := preload("res://game/presentation/cinematics/death_double.gd")
var shots: DeathShots
var variant := "full"
var _cue_rows: Array
var _furthest := -1.0
var _voice_owner := ""
var _caption := ""
var _quiet := false
var _prior_cut := false
var _saved_duck := 0.0
var _duck_end := 0.0
var _skip_layer: CanvasLayer
var _skip_button: Button
var _skip_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _owns_mouse := false

static func has(cause: String) -> bool:
	return DeathSceneCatalog.SCENES.has(cause)

static func duration(cause: String, fallback: float) -> float:
	return float(LENGTH.get(cause, fallback))

static func resolve(source: String, effect: String) -> String:
	return DeathSceneCatalog.resolve(source, effect)

static func title(cause: String) -> String:
	return DeathSceneCatalog.title(cause)

func begin_live(cause: String, player: PlayerController, world: Node3D, ui: GameUI, duration: float, reduced: bool = false, version: String = "full", camera_override: Camera3D = null) -> void:
	variant = version
	var seconds := DeathSceneCatalog.SHORT_SECONDS if version == "short" else duration
	begin(cause,player,world,ui,seconds,reduced,camera_override,true)

func _build_scene() -> void:
	if live_scene:
		if is_instance_valid(_ui):
			_prior_cut = _ui._cut_active
			_ui.cut_mode(true)
		_cue_rows = CueSheet.script_for(fx)
		_furthest = -1.0
		_quiet = false
		_voice_owner = "death_%d" % get_instance_id()
		if is_instance_valid(audio):
			_saved_duck = audio._duck_until
			audio.duck(dur)
			_duck_end = audio._duck_until
	if live_scene and is_instance_valid(_world) and DeathSceneCatalog.uses_live_world(fx):
		shots = DeathInPlace.new(self)
		shots.build()
		return
	match fx:
		"crowd": CrowdDeath.build(self)
		"void": MazeDeath.build_lost(self)
		"abyss":
			MazeDeath.build_fall(self)
			if live_scene:
				var body := Double.make(character)
				var previous: Node3D = d["man"]
				d["pad"].add_child(body)
				body.transform = previous.transform
				previous.hide()
				d["man"] = body
		_:
			shots = DeathShots.new(self)
			shots.build()

func _present_scene(time: float) -> void:
	var t := DeathSceneCatalog.sample_time(fx,time,variant) if live_scene else clampf(time / maxf(.1,dur),0,1)
	var source_time := t * float(LENGTH[fx]) if live_scene else time
	match fx:
		"crowd":
			if live_scene: _direct_crowd(t)
			else: CrowdDeath.update(self,time)
		"void":
			MazeDeath.update_lost(self,t*3.6 if live_scene else time)
			if live_scene: _direct_lost(t)
		"abyss":
			MazeDeath.update_fall(self,t*3.6 if live_scene else time)
			if not d.mark.visible: d.mark.transform = Transform3D.IDENTITY
			if live_scene:
				d.man.sample("idle",source_time)
				if _ui != null: _ui.cut_flash(0 if reduced_flash else .14*ss(t,.79,.83)*(1-ss(t,.84,.90)))
		_:
			if shots != null: shots.present(t)
	if live_scene:
		var sheet: Dictionary = DeathSceneCatalog.BEATS[fx]
		var coda: bool = t >= sheet.coda[0]
		var has_still := false
		if shots is DeathInPlace:
			has_still = shots.present_aftermath(t,variant == "full")
		elif fx == "crowd" and variant == "full": has_still = true
		if _ui != null:
			# Start white adaptation during the last subjective shot. It takes
			# at least .8 seconds even when the original closing beat is shorter.
			var start: float = sheet.last[0] if sheet.veil == 10 else sheet.coda[0]-.025
			var close := ss(t,start,start + maxf(.8 if reduced_flash else .35, (1-start)*float(LENGTH[fx]))/float(LENGTH[fx]))
			if has_still and sheet.aftermath != "": close = 0.0
			if coda and variant == "short": close = ss(t,sheet.coda[0],1.0)
			var style := int(sheet.veil)
			if shots is DeathInPlace and not has_still:
				var mask: Vector2 = shots.subjective_mask(t)
				if mask.y > close:
					style = int(mask.x)
					close = mask.y
			_ui.show_death_scene(fx,close,style,reduced_flash)
		_direct_audio(t,time)
		if distortion == 0: cam.fov = _camera_fov
		if shk == 0: cam.rotation.z = 0
		if options == null and reduced_flash and shots is DeathInPlace:
			cam.transform = _camera_transform
			cam.fov = _camera_fov

	if is_instance_valid(_skip_button):
		_skip_button.visible = time >= .6

func _direct_crowd(t: float) -> void:
	cam.transform = _camera_transform
	var coda := minf(float(DeathSceneCatalog.BEATS[fx].coda[0]),1.0-.8/float(LENGTH[fx]))
	var cabin_time := 3.24*t/coda if t < coda else lerpf(3.31,4.2,(t-coda)/(1-coda))
	CrowdDeath.update(self,cabin_time)
	for i in d.hands.size():
		if i >= 6 or t<.40+i*.039 or t>.78: d.hands[i].hide()
	d.full.visible = t<.20
	d.lamp.visible = t<.76
	if reduced_flash:
		d.panel_light.light_energy = lerpf(2.5,7,ss(t,.70,.86))
		shade(.15+.47*ss(t,.30,.62)-.21*ss(t,.70,.86))
	if t>=coda and variant=="full":
		var card: Node3D = d.card
		var seat := F.to_global(Vector3(-.16,.75,.06))
		cam.global_transform = Transform3D(Basis.IDENTITY,seat).looking_at(card.global_position,Vector3.UP)
		cam.fov = _camera_fov
		shade(.04)

func _direct_lost(t: float) -> void:
	var corridor: MultiMeshInstance3D = d.doors[1]
	# White leaks through each door before every sign becomes identical.
	var m := corridor.material_override as StandardMaterial3D
	if m != null:
		var gleam := ss(t,0,.12)*(1-ss(t,.13,.32))
		m.albedo_color = Color(.18,.19,.19).lerp(Color(.83,.85,.84),gleam)
	for i in MazeDeath.DOORS.size():
		var door: Array = MazeDeath.DOORS[i]
		var angle := PI if door[0]=="f" else (0.0 if door[0]=="b" else (-PI/2 if door[0]=="l" else PI/2))
		var x := 1.30 if door[0]=="l" else (-1.30 if door[0]=="r" else 0.0)
		var z := 9.0 if door[0]=="f" else (-9.0 if door[0]=="b" else float(door[1]))
		var open := 1.0-ss(t,.60+i*.033,.69+i*.033)
		for j in 3:
			var part: Array = MazeDeath.PARTS[j]
			set_i(d.doors[j],i,Vector3(x+float(part[4])*sin(angle),part[3],z+float(part[4])*cos(angle)),Vector3(0,angle,0),Vector3(maxf(.001,open),1,1))

	if not d.has("door_marks"):
		d["door_marks"] = []
		for coords: Array in MazeDeath.DOORS:
			var mark := Node3D.new()
			var side := String(coords[0])
			put(mark,1.16 if side=="l" else (-1.16 if side=="r" else 0.0),1.65,8.92 if side=="f" else (-8.92 if side=="b" else coords[1]))
			mark.rotation.y = PI/2 if side=="l" else (-PI/2 if side=="r" else (PI if side=="f" else 0.0))
			for key: String in MazeCut.DISPLAY_SEGMENTS:
				if not MazeCut.IMPOSSIBLE_DIGIT.contains(key): continue
				var seg: Array = MazeCut.DISPLAY_SEGMENTS[key]
				var bar := box(seg[2]*.20,seg[3]*.20,.008,Color("aaa9a2"),-1,0,0,0)
				bar.reparent(mark,false)
				bar.position = Vector3(seg[0]*.20,seg[1]*.20,0)
				if key in ["h","i"]: bar.rotation.z = 1.05 if key=="h" else -1.05
			d.door_marks.append(mark)
	for i in d.door_marks.size():
		var mark: Node3D = d.door_marks[i]
		var intensity := ss(t,.38,.54)*(1-ss(t,.68+i*.025,.75+i*.025))
		mark.scale = Vector3.ONE*maxf(.001,intensity)
	# Long, deliberate turn. The legacy frame function remains available to migration tests.
	view(t,2.25*ss(t,.12,.67),-.04+.14*ss(t,.5,.7),-.55*ss(t,.45,.8))
	if reduced_flash: shade(.18*ss(t,0,.22)+.55*ss(t,.62,.94))

func _direct_audio(t: float, seconds: float) -> void:
	var newest := -1
	# Seeking skips intervening cues. Rewinding never re-arms already heard ones.
	for i in _cue_rows.size():
		var at := float(_cue_rows[i][0])
		if at > _furthest and at <= t+.00001: newest = i
	_furthest = maxf(t,_furthest)
	if newest >= 0 and seconds < dur-.3:
		var row: Array = _cue_rows[newest]
		var opts: Dictionary = row[2].duplicate()
		if ambience_enabled or not opts.get("ambient",false):
			opts["owner"] = _voice_owner
			if shots is DeathInPlace:
				opts["pos"] = shots.sound_position()
				opts["world_pos"] = true
			else: opts["pan"] = -.22 if newest < 2 else .12
			_cued["sheet_%d" % newest] = true
			snd(String(row[1]),opts)
	var caption := ""
	for row: Array in _cue_rows:
		if row[2].has("subtitle") and t >= float(row[0]) and (t-float(row[0]))*float(LENGTH[fx]) <= 1.25:
			caption = String(row[2].get("subtitle",""))
	if seconds >= dur-.3:
		caption = ""
		if not _quiet:
			_quiet = true
			if is_instance_valid(audio): audio.stop_owned(_voice_owner)
	if _ui != null and subtitles and caption != _caption:
		_ui.cut_caption(caption)
		_caption = caption

## Offered only during a live death, never over the archive's return/preview controls.
func offer_skip(callback: Callable) -> void:
	if not on or is_instance_valid(_skip_layer): return
	_skip_mouse_mode = Input.mouse_mode
	_owns_mouse = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_skip_layer = CanvasLayer.new()
	_skip_layer.layer = 18
	add_child(_skip_layer)
	_skip_button = Button.new()
	_skip_button.theme = GameUI.BASE_THEME
	_skip_button.text = "跳过演出"
	_skip_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_button.position = Vector2(-178,-72)
	_skip_button.size = Vector2(150,48)
	_skip_button.visible = k >= .6
	_skip_button.pressed.connect(func() -> void:
		if on and k >= .6 and callback.is_valid(): callback.call())
	_skip_layer.add_child(_skip_button)

func _restore() -> void:
	if not _restored and live_scene:
		if is_instance_valid(_ui):
			_ui.show_death_scene(fx,0)
			_ui.cut_mode(_prior_cut)
			if _caption != "": _ui.cut_caption("")
		_caption = ""
		if is_instance_valid(audio):
			audio.stop_owned(_voice_owner)
			if is_equal_approx(audio._duck_until,_duck_end): audio._duck_until = _saved_duck
	if shots != null: shots.restore()
	super._restore()
	if _owns_mouse:
		Input.mouse_mode = _skip_mouse_mode
		_owns_mouse = false
	if is_instance_valid(_skip_layer):
		_skip_layer.hide()
		_skip_layer.queue_free()
	_skip_layer = null
	_skip_button = null
	shots = null
