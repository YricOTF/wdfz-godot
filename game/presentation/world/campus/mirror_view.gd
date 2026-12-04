class_name MirrorView
extends Node3D
## A mirror camera sees two complete pupil models. Both are clipped by the physical mirror's
## aperture. The buffer determines how late the nearer pupil moves at the current SAN tier.
const NEAR := 2.6
const LAG := 0.5
const BUFFER_SECONDS := 1.2

var _mirrors: Array = []            # {"g": Node3D, "fig": Node3D, "arm": Node3D, "w": Vector2, "n": Vector2}
var _buf: Array = []                # [t, lateral, facing]
var _t := 0.0
var _view: SubViewport
var _pair: Node3D
var _pupil: OtherworldFigure
var _echo: OtherworldFigure
var _last_image := -1.0



## 0 in step, 1 a beat behind, 2 turned away and still facing you, 3 it moves first.
static func tier_of(san: float) -> int:
	return TalesModule.tier_of(san)


static func lateral(me: Vector2, w: Vector2, n: Vector2) -> float:
	return ((me.x - w.x) * -n.y + (me.y - w.y) * n.x) * CampusGeometry.U2M


## 1 = squarely facing the mirror.
static func facing(ang: float, n: Vector2) -> float:
	return -(cos(ang) * n.x + sin(ang) * n.y)


## The sample from `lag` seconds ago.
static func lagged(buf: Array, t: float, lag: float) -> Array:
	var p: Array = buf[0]
	for i in range(buf.size() - 1, -1, -1):
		if float(buf[i][0]) <= t - lag:
			p = buf[i]
			break
	return p


func _mat(c: Color, emit: Color = Color.BLACK) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if emit != Color.BLACK:
		m.emission_enabled = true
		m.emission = emit
	return m


func count() -> int:
	return _mirrors.size()


func build(room: Dictionary, spots: Array) -> void:
	for c in get_children():
		c.queue_free()
	_view = null
	_pair = null
	_mirrors = []
	_buf = []
	if room.is_empty():
		return
	for sp: Dictionary in spots:
		var n: Vector2 = sp["n"]
		var s := CampusGeometry.to_scene(room, sp["glass"])
		var g := Node3D.new()
		g.position = Vector3(s.x, TalesModule.MIRROR["height"], s.y)
		g.rotation.y = atan2(n.x, n.y)
		var frame := SchoolObjectModels.make("mirror_frame", SchoolObjectModels.FIXTURES)
		frame.position.z = -0.007
		g.add_child(frame)
		var glass := MeshInstance3D.new()
		var glass_size := Vector2(TalesModule.MIRROR["glass_width"], TalesModule.MIRROR["glass_height"])
		glass.mesh = SchoolObjectModels.raw_mesh("mirror_glass", SchoolObjectModels.FIXTURES)
		var silver := ShaderMaterial.new()
		silver.shader = preload("res://game/presentation/world/campus/silver_mirror.gdshader")
		silver.set_shader_parameter("silver", ReferenceFinishes.material("L06",0).albedo_texture)
		silver.set_shader_parameter("patina", ReferenceFinishes.material("O08",0).albedo_texture)
		RenderMaterials.set_override(glass, silver)
		g.add_child(glass)
		# An oxidised upper bevel and one imperfect wiped strip leave the figure readable.
		for side: float in [-1, 1]:
			var bevel := MeshInstance3D.new()
			var strip := BoxMesh.new()
			strip.size = Vector3(.012, glass_size.y, .007)
			bevel.mesh = strip
			bevel.position = Vector3(side * (glass_size.x*.5-.006), 0, .004)
			RenderMaterials.set_override(bevel, ReferenceFinishes.material("O08", CampusData.tier))
			g.add_child(bevel)
		if CampusData.tier >= 2:
			var mist := MeshInstance3D.new()
			var patch := QuadMesh.new()
			patch.size = Vector2(glass_size.x, glass_size.y * .12)
			mist.mesh = patch
			mist.position = Vector3(0, -glass_size.y*.44, .004)
			RenderMaterials.set_override(mist, ReferenceFinishes.material("L08", CampusData.tier))
			g.add_child(mist)
		var fig := MeshInstance3D.new()
		var aperture := QuadMesh.new()
		aperture.size = glass_size - Vector2(.014, .014)
		fig.mesh = aperture
		fig.position.z = .006
		fig.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fig.visible = false
		g.add_child(fig)
		# The palm leaves five faint pressure marks on the real silvered surface when raised.
		var arm := MeshInstance3D.new()
		var palm := SphereMesh.new()
		palm.radius = .020
		palm.height = .055
		palm.radial_segments = 12
		palm.rings = 6
		arm.mesh = palm
		arm.scale = Vector3(1.1, 1, .05)
		arm.position = Vector3(-.12, -.04, .010)
		var wet := _mat(Color(.48, .53, .51, .19))
		wet.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		arm.material_override = wet
		for finger in 5:
			var mark := MeshInstance3D.new()
			mark.mesh = palm
			mark.material_override = wet
			mark.scale = Vector3(.20, .37, 1)
			mark.position = Vector3((finger-2) * .008, .032 - .003 * absf(finger-2), 0)
			arm.add_child(mark)
		arm.visible = false
		fig.add_child(arm)
		add_child(g)
		_mirrors.append({"g": g, "fig": fig, "arm": arm, "w": sp["w"], "n": n})


func _prepare_reflection() -> void:
	if is_instance_valid(_view): return
	_view = SubViewport.new()
	_view.size = Vector2i(252, 332) if CampusData.tier > 0 else Vector2i(156, 206)
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = .80
	camera.position = Vector3(0, 1.34, -2.0)
	_view.add_child(camera)
	camera.look_at(Vector3(0, 1.34, 0))
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("a7b4bd")
	env.ambient_light_energy = .56
	env_node.environment = env
	_view.add_child(env_node)
	var key := DirectionalLight3D.new()
	key.position = Vector3(-2, 3, -2.4)
	key.light_energy = .80
	_view.add_child(key)
	key.look_at(Vector3.ZERO)
	_pair = Node3D.new()
	_view.add_child(_pair)
	_pupil = OtherworldFigure.make("person")
	_echo = OtherworldFigure.make("person", null, 1)
	_pair.add_child(_pupil)
	_pair.add_child(_echo)
	_pupil.position.x = .049
	_echo.position = Vector3(-.086, -.021, .22)
	_echo.face.rotation = Vector3(-.065, -.13, -.085)
	for part: MeshInstance3D in _echo.find_children("*", "MeshInstance3D", true, false):
		for i in part.mesh.get_surface_count():
			var base := part.mesh.surface_get_material(i) as BaseMaterial3D
			if base == null: continue
			var shadow := base.duplicate() as BaseMaterial3D
			shadow.albedo_color *= Color("929994")
			part.set_surface_override_material(i, shadow)
	_echo.rotation.y = -.14
	var silver := StandardMaterial3D.new()
	silver.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	silver.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	silver.albedo_color = Color(.65, .72, .73, .86)
	silver.albedo_texture = _view.get_texture()
	for m: Dictionary in _mirrors:
		(m.fig as MeshInstance3D).material_override = silver


## me: the player in old world units; ang the facing; raise 0..1 from TalesModule.
func update(delta: float, me: Vector2, ang: float, san: float, raise: float, active: bool) -> void:
	if _mirrors.is_empty():
		return
	_t += delta
	var best: Dictionary = {}
	var bd := INF
	for m: Dictionary in _mirrors:
		var d := me.distance_to(m["w"]) * CampusGeometry.U2M
		(m["fig"] as Node3D).visible = false
		if d < bd:
			bd = d
			best = m
	if best.is_empty() or not active or bd >= NEAR * 1.6:
		return
	(best.fig as Node3D).visible = true
	var t := tier_of(san)
	_buf.append([_t, lateral(me, best["w"], best["n"]), facing(ang, best["n"])])
	while _buf.size() > 2 and float(_buf[1][0]) < _t - BUFFER_SECONDS:
		_buf.pop_front()
	var p := lagged(_buf, _t, LAG if t >= 1 else 0.0)
	_prepare_reflection()
	_pair.position.x = clampf(float(p[1]), -.55, .55) * .25
	_pupil.rotation.y = 0.0 if t >= 2 or float(p[2]) > 0.0 else PI
	_echo.rotation.y = -.12 if t >= 2 else _pupil.rotation.y - .10
	_echo.visible = t >= 1
	_pupil.raise_palm(raise)
	(best.arm as Node3D).visible = raise > .02
	if _t - _last_image >= (.09 if CampusData.tier > 0 else .16):
		_last_image = _t
		_view.render_target_update_mode = SubViewport.UPDATE_ONCE
