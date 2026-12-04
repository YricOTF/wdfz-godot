class_name AtmosPresentation
extends RefCounted
## One short-lived, local effect. Moving figures are visual nodes without bodies.
## Camera offsets, temporary signage, mixer levels and drawn ink are always undone.
var event: Dictionary = {}
var elapsed := 0.0
var _light: CampusLighting


static func light_envelope(t: float, reduced: bool) -> float:
	if reduced: return -sin(PI * clampf(t / .30, 0.0, 1.0)) if t < .30 else 0.0
	return clampf(t / .06, 0.0, 1.0) if t < .06 else clampf(1.0 - (t - .06) / .8, 0.0, 1.0)


static func direction(camera: Camera3D, point: Vector3) -> String:
	var relative := camera.to_local(point)
	var angle := atan2(relative.x, -relative.z)
	return ["前方", "右前方", "右侧", "右后方", "后方", "左后方", "左侧", "左前方"][posmod(roundi(angle / (PI / 4.0)), 8)]


func show_event(app: GameApp, cue: Dictionary) -> void:
	if cue.is_empty() or app.session == null or cue.scene != app.session.world_id: return
	if not app._atmos_permits(cue): return
	clear(app)
	event = cue.duplicate()
	elapsed = 0.0
	var id := String(cue.id)
	var camera := app.player.camera
	var caption := ""
	match id:
		"F1":
			var reduced := app.settings.get_int("reduce_flash") == 1
			var gain := db_to_linear(-6.0) if reduced else 1.0
			app.audio.play("distant.slam", {"k": gain, "owner": "atmos.hit"})
			app.audio.play("threat.heartLow", {"k": .48 * gain, "pitch": .70, "owner": "atmos.hit"})
			caption = "［炸响］"
		"F2":
			var p := _room_point(app, cue, camera.global_position.y - .2)
			var muffled := bool(cue.muffled) or _obstructed(app, camera.global_position, p)
			app.audio.play("distant.giggle", {"pos": p, "world_pos": true, "lp": .36 if muffled else 1.0, "owner": "atmos.laugh", "unit": 7.0})
			caption = "［笑声，%s］" % direction(camera, p)
			if not app.lan.playing() and not app.investigation().visible("hall:laughter"):
				app.investigation().set_context(app._invest_context())
				app.investigation().record("hall:laughter", AtmosDirector.LAUGH_NOTE, "推测", app._location_name())
		"F6":
			app.audio.play("distant.tinnitus", {"k": .70, "sustain": true, "owner": "atmos.ear"})
			caption = "［耳鸣］"
	if not caption.is_empty(): app.ui.show_sound_caption(caption)
	_paint(app)


func step(app: GameApp, dt: float) -> void:
	if event.is_empty(): return
	elapsed += dt
	if app.session == null or app.session.world_id != event.scene or elapsed >= float(event.seconds) or not app._atmos_permits(event):
		clear(app)
		return
	_paint(app)


func _paint(app: GameApp) -> void:
	var t := elapsed
	var length := float(event.seconds)
	match String(event.id):
		"F1":
			var k := light_envelope(t, app.settings.get_int("reduce_flash") == 1)
			app.ui.scene_post().parameter("atmos_light", k)
			if OS.has_feature("android"):
				var world := app._campus_world()
				if world != null and world.lighting != null:
					_light = world.lighting
					# Direct Android output uses the existing 3D exposure (no screen copy).
					_light.env.tonemap_exposure = _light.brightness * _light.post_exposure * (1.0 + .16 * maxf(0.0, k))
		"F6":
			if length - t <= .32: app.audio.fade_owned("atmos.ear")
			app.audio.ear_pressure(minf(clampf(t / .13, 0.0, 1.0), clampf((length - t) / .28, 0.0, 1.0)))


func _room_point(app: GameApp, cue: Dictionary, height: float) -> Vector3:
	var xy := CampusGeometry.to_scene(app.campus().room(app.session.world_id), Vector2(cue.x, cue.y))
	var at := app.router.coordinate_frame.to_global(Vector3(xy.x, 0, xy.y))
	at.y = height
	return at


func _obstructed(app: GameApp, eye: Vector3, at: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(eye, at, 1, [app.player.get_rid()])
	return not app.player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func clear(app: GameApp) -> void:
	if event.is_empty(): return
	var id := String(event.id)
	event = {}
	if not is_instance_valid(app.ui): return
	match id:
		"F1":
			app.ui.scene_post().parameter("atmos_light", 0.0)
			if is_instance_valid(_light) and _light.env != null: _light.env.tonemap_exposure = _light.brightness * _light.post_exposure
			_light = null
		"F6":
			app.audio.ear_pressure(0.0)
			app.audio.fade_owned("atmos.ear")
