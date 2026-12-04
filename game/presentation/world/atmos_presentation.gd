class_name AtmosPresentation
extends RefCounted
## One short-lived, local effect. Moving figures are visual nodes without bodies.
## Camera offsets, temporary signage, mixer levels and drawn ink are always undone.
const OUTLINE := preload("res://game/presentation/world/atmos_outline.gdshader")
var event: Dictionary = {}
var elapsed := 0.0
var start_clock := 0.0
var shape: Node3D
var sign_label: Label3D
var original_sign := ""
var _model: Node3D
var _smoke: Node3D
var _smoke_material: StandardMaterial3D
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _offset := Vector2.ZERO
var _light: CampusLighting


static func light_envelope(t: float, reduced: bool) -> float:
	if reduced: return -sin(PI * clampf(t / .30, 0.0, 1.0)) if t < .30 else 0.0
	return clampf(t / .06, 0.0, 1.0) if t < .06 else clampf(1.0 - (t - .06) / .8, 0.0, 1.0)


static func direction(camera: Camera3D, point: Vector3) -> String:
	var relative := camera.to_local(point)
	var angle := atan2(relative.x, -relative.z)
	return ["前方", "右前方", "右侧", "右后方", "后方", "左后方", "左侧", "左前方"][posmod(roundi(angle / (PI / 4.0)), 8)]


func clock_minutes(real_minutes: float) -> float:
	if event.get("id") != "F4" or elapsed >= float(event.seconds) or not AtmosDirector.clock_safe(real_minutes): return real_minutes
	match int(event.mode):
		0: return start_clock - elapsed * 3.0
		1: return start_clock
		_: return real_minutes + float(event.shift)


func show_event(app: GameApp, cue: Dictionary) -> void:
	if cue.is_empty() or app.session == null or cue.scene != app.session.world_id: return
	if not app._atmos_permits(cue): return
	clear(app)
	event = cue.duplicate()
	elapsed = 0.0
	start_clock = app.school().tsec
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
		"F3", "F7", "F8":
			_figure(app, cue)
		"F6":
			app.audio.play("distant.tinnitus", {"k": .70, "sustain": true, "owner": "atmos.ear"})
			caption = "［耳鸣］"
		"F9":
			app.audio.play("world.crackle", {"k": .45, "owner": "atmos.signal"})
			caption = "［电流声］"
	if not caption.is_empty(): app.ui.show_sound_caption(caption)
	app.playtest.horror.atmos_started(id, cue.area, app.player.moving)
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
		"F3":
			if not is_instance_valid(shape): return
			var rush := smoothstep(0.0, .60, t)
			var at := _from.lerp(_to, rush)
			# A moving player can approach the endpoint before the rush concludes.
			var cam := app.player.camera.global_position
			var delta := Vector2(at.x - cam.x, at.z - cam.z)
			if delta.length() < 2.0:
				var safe := delta.normalized() if delta.length_squared() > .0001 else Vector2(_to.x - _from.x, _to.z - _from.z).normalized()
				at.x = cam.x + safe.x * 2.0
				at.z = cam.z + safe.y * 2.0
			shape.global_position = at
			var dissipate := smoothstep(.60, length, t)
			_model.visible = t < .60
			_smoke.visible = t >= .60
			_smoke.scale = Vector3.ONE * (1.0 + .90 * dissipate)
			_smoke_material.albedo_color.a = .45 * (1.0 - dissipate)
			var impulse := sin(PI * clampf((t - .48) / .24, 0.0, 1.0))
			_camera_offset(app, Vector2(.014 * sin(t * 55.0), .009 * cos(t * 42.0)) * impulse if app.settings.get_int("shake") != 0 else Vector2.ZERO)
			var warp := float(app.settings.get_int("distortion")) * .5 * sin(PI * dissipate)
			app.ui.scene_post().parameter("atmos_ripple", warp)
			# Direct mobile rendering uses the smoke geometry for the same ripple.
			_smoke.rotation.z = warp * .15
		"F4":
			app._phone_clock()
		"F5":
			var view := app.ui.map_view
			if is_instance_valid(view):
				var px := clampf(view.cell * 1.75, 16.0, 44.0) if view.plan.is_empty() else 30.0
				view.appearance_offset = Vector2.from_angle(float(event.angle)) * px * (1.0 - smoothstep(0.0, length, t))
		"F6":
			if length - t <= .32: app.audio.fade_owned("atmos.ear")
			app.audio.ear_pressure(minf(clampf(t / .13, 0.0, 1.0), clampf((length - t) / .28, 0.0, 1.0)))
		"F8":
			if _model is StudentAvatar: (_model as StudentAvatar).advance("idle", .0)
		"F9":
			var strength := smoothstep(0.0, .065, t) * (1.0 - smoothstep(length - .10, length, t))
			app.ui.scene_post().signal_disturbance(strength, float(event.side), app.settings.get_int("distortion") != 0, app.settings.get_int("reduce_flash") == 1)


func _room_point(app: GameApp, cue: Dictionary, height: float) -> Vector3:
	var xy := CampusGeometry.to_scene(app.campus().room(app.session.world_id), Vector2(cue.x, cue.y))
	var at := app.router.coordinate_frame.to_global(Vector3(xy.x, 0, xy.y))
	at.y = height
	return at


func _obstructed(app: GameApp, eye: Vector3, at: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(eye, at, 1, [app.player.get_rid()])
	return not app.player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _visible_distance(app: GameApp, eye: Vector3, dir: Vector3, limit: float) -> float:
	var ray := PhysicsRayQueryParameters3D.create(eye, eye + dir * limit, 1, [app.player.get_rid()])
	var hit := app.player.get_world_3d().direct_space_state.intersect_ray(ray)
	return limit if hit.is_empty() else maxf(0.0, eye.distance_to(hit.position) - .55)


func _figure(app: GameApp, cue: Dictionary) -> void:
	var cam := app.player.camera
	var id := String(cue.id)
	if id == "F8" and _change_sign(app, cam): return
	shape = Node3D.new()
	shape.name = "AtmosApparition"
	app.router.coordinate_frame.add_child(shape)
	var eye := cam.global_position
	var forward := -cam.global_basis.z.slide(Vector3.UP).normalized()
	var side := forward.cross(Vector3.UP) * float(cue.side)
	var feet := app.player.global_position.y
	if id == "F8":
		_from = _room_point(app, cue, feet)
		var student := StudentAvatar.new()
		var i := StudentCast.IDS.find(app.session.character_id)
		student.dress(StudentCast.IDS[(i + 1) % StudentCast.IDS.size()])
		student.advance("idle", 0.0)
		_model = student
	else:
		var reduced := app.settings.get_int("reduce_flash") == 1
		var highlight := Color("#161a1e") if id == "F7" and not reduced else Color.BLACK
		_model = FigureModel.make("roam" if id == "F3" else "person", Color("#090c10"), true, .77 if id == "F3" else .92, highlight)
		if id == "F7" and reduced:
			var ink := ShaderMaterial.new()
			ink.shader = OUTLINE
			for part: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
				part.material_override = ink
		# Project from a fixed point near the edge on both wide and portrait viewports.
		var viewport := cam.get_viewport().get_visible_rect().size
		var px := Vector2(viewport.x * (.08 if int(cue.side) < 0 else .92), viewport.y * .50)
		var distance := 7.0 if id == "F3" else 5.0
		var edge := cam.project_ray_normal(px).slide(Vector3.UP).normalized()
		var limit := _visible_distance(app, eye, edge, distance)
		if limit < 2.6:
			px.x = viewport.x - px.x
			var other := cam.project_ray_normal(px).slide(Vector3.UP).normalized()
			var far := _visible_distance(app, eye, other, distance)
			if far > limit:
				limit = far
				edge = other
				side = -side
		_from = eye + edge * maxf(2.3, limit)
		_from.y = feet
		_to = eye + (forward + side * .16).normalized() * 2.0
		_to.y = feet
	shape.add_child(_model)
	shape.global_position = _from
	shape.look_at(Vector3(eye.x, feet, eye.z), Vector3.UP)
	if id == "F3": _make_smoke()


## Only an existing, legible broadcast-room door plate can change. The lettering
## returns when the effect ends, even if a scene change replaces the sign itself.
func _change_sign(app: GameApp, cam: Camera3D) -> bool:
	var world := app._campus_world()
	if world == null or world.broadcast_props == null: return false
	for label: Label3D in world.broadcast_props.find_children("*", "Label3D", true, false):
		if not label.text.begins_with("广播站") or not cam.is_position_in_frustum(label.global_position): continue
		if cam.global_position.distance_to(label.global_position) > 12.0 or _obstructed(app, cam.global_position, label.global_position): continue
		sign_label = label
		original_sign = label.text
		label.text = label.text.replace("广播站", "广默站")
		return true
	return false


func _make_smoke() -> void:
	_smoke = Node3D.new()
	shape.add_child(_smoke)
	_smoke.hide()
	_smoke_material = FigureModel.material(Color(.10, .12, .14, .45), true)
	_smoke_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var sphere := SphereMesh.new()
	sphere.radial_segments = 8
	sphere.rings = 4
	for i in 6:
		var wisp := MeshInstance3D.new()
		wisp.mesh = sphere
		wisp.material_override = _smoke_material
		wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var angle := float(i) * 2.4
		wisp.position = Vector3(.16 * sin(angle), .35 + .21 * i, .12 * cos(angle))
		wisp.scale = Vector3(.46, .49, .36)
		_smoke.add_child(wisp)


func _camera_offset(app: GameApp, value: Vector2) -> void:
	var cam := app.player.camera
	cam.h_offset += value.x - _offset.x
	cam.v_offset += value.y - _offset.y
	_offset = value


func clear(app: GameApp) -> void:
	if event.is_empty(): return
	var id := String(event.id)
	event = {}
	if is_instance_valid(shape):
		shape.hide()
		shape.queue_free()
	shape = null
	_model = null
	_smoke = null
	_smoke_material = null
	if is_instance_valid(sign_label): sign_label.text = original_sign
	sign_label = null
	if not is_instance_valid(app.ui): return
	match id:
		"F1":
			app.ui.scene_post().parameter("atmos_light", 0.0)
			if is_instance_valid(_light) and _light.env != null: _light.env.tonemap_exposure = _light.brightness * _light.post_exposure
			_light = null
		"F3":
			_camera_offset(app, Vector2.ZERO)
			app.ui.scene_post().parameter("atmos_ripple", 0.0)
		"F4":
			if app.session != null: app._phone_clock()
		"F5":
			if is_instance_valid(app.ui.map_view): app.ui.map_view.appearance_offset = Vector2.ZERO
		"F6":
			app.audio.ear_pressure(0.0)
			app.audio.fade_owned("atmos.ear")
		"F9":
			app.ui.scene_post().signal_disturbance(0.0, 0.0, false, false)
			app.audio.fade_owned("atmos.signal")
