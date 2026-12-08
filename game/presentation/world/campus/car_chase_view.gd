class_name CarChaseView
extends Node3D
## The cabin and road share the driving state. A second camera renders the
## roadway and pursuers behind the left door into the mirror glass.

const STAGE_ORIGIN := Vector3(0, 400.0, 0)
const EYE := 1.25
const CABIN_LAYER := 18
const PURSUIT_LAYER := 19
const SHADE_OFFSETS := [-.55, .50, -.96, .95, .18, -.36]
const CABIN := preload("res://game/presentation/world/campus/car_chase_cabin.gd")
const HIGHWAY := preload("res://game/presentation/world/campus/car_chase_highway.gd")
const MIRROR := preload("res://game/presentation/world/campus/car_chase_mirror.gdshader")
const GESTURES := preload("res://game/presentation/actors/hand_gestures.gd")

var shake_enabled := true
var camera := Camera3D.new()
var _highway: HIGHWAY
var _wheel: Node3D
var _speed_needle: Node3D
var _tach_needle: Node3D
var _mirror := SubViewport.new()
var _rear := Camera3D.new()
var _lamps := Node3D.new()
var _shades: Array[OtherworldFigure] = []
var _state: Dictionary = {}
var _previous_speed := 0.0
var _damage := 3
var _impact := 0.0
var _pitch := 0.0
var _roll := 0.0
var _age := 0.0


func _ready() -> void:
	camera.name = "DriverCamera"
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = 102.0
	camera.near = .045
	camera.far = 230.0
	camera.environment = _night()
	camera.set_cull_mask_value(PURSUIT_LAYER, false)
	add_child(camera)
	_highway = HIGHWAY.new()
	_highway.name = "Highway"
	add_child(_highway)
	_build_dash()
	_build_lamps()
	_build_pursuit()
	update(CarChaseRules.new_state())


static func _night() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var dome := ProceduralSkyMaterial.new()
	dome.sky_top_color = Color("#151c26")
	dome.sky_horizon_color = Color("#363e43")
	dome.ground_horizon_color = dome.sky_horizon_color
	dome.ground_bottom_color = Color("#22292b")
	dome.sun_angle_max = 0.0
	sky.sky_material = dome
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#98a3ae")
	env.ambient_light_energy = .52
	env.fog_enabled = true
	env.fog_light_color = Color("#373e44")
	env.fog_density = .013
	env.fog_sky_affect = 0.0
	return env


static func build_cabin(parent: Node3D, night_drive := false) -> Node3D:
	var dash := _cabin_part("dashboard", night_drive)
	parent.add_child(dash)
	var column := Node3D.new()
	column.name = "SteeringColumn"
	column.position = Vector3(0, -.218, -.45)
	column.rotation.x = atan2(-.455, .89)
	parent.add_child(column)
	var wheel := _cabin_part("driver_rim", night_drive)
	column.add_child(wheel)
	return wheel


static func _cabin_part(id: String, night_drive: bool) -> MeshInstance3D:
	var part := SchoolObjectModels.make(id, SchoolObjectModels.VEHICLE)
	for slot in part.mesh.get_surface_count():
		var surface := part.get_active_material(slot) as StandardMaterial3D
		var finish := String(surface.get_meta("reference_id",""))
		if night_drive and id == "dashboard" and finish in ["N02", "N03", "N04", "K04", "L03", "P04"]:
			# The driving shell supplies the dashboard, trim and vent geometry.
			var hidden := StandardMaterial3D.new()
			hidden.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			hidden.albedo_color.a = 0.0
			RenderMaterials.set_surface_override(part, slot, hidden)
			continue
		if finish not in ["N02","N03","N04","P04","K04","L02","L04","K06"]: continue
		if id == "driver_rim" and finish in ["N02","N03"]:
			var graphite := ShaderMaterial.new()
			graphite.shader = preload("res://game/presentation/world/campus/cockpit_leather.gdshader")
			graphite.set_shader_parameter("hide_grain",surface.albedo_texture)
			if night_drive:
				# The escape scene has an additional night adaptation pass. The gauges spill
				# a little light across the wheel's lip after the surrounding road goes dark.
				graphite.set_shader_parameter("graphite", Color("#202624"))
				graphite.set_shader_parameter("sidelight", Color("#5b625e"))
			graphite.resource_name = surface.resource_name
			RenderMaterials.set_surface_override(part,slot,graphite)
			continue
		var material := surface.duplicate() as StandardMaterial3D
		material.resource_name = surface.resource_name
		var rim := id == "driver_rim"
		var luminous := finish == "P04"
		# Instrument spill is visible even after the night camera adapts. The diffuse
		# finish avoids a round point-light hotspot directly beneath the gauges.
		material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		material.emission_enabled = true
		material.emission_texture = material.albedo_texture
		material.emission = Color("#202925") if rim else Color("#29332f")
		material.emission_energy_multiplier = .30 if rim else .62
		if finish in ["N02","N03","N04","K04"]:
			material.albedo_color = Color("#838b83") if finish == "N03" else Color("#787e78")
			material.emission_energy_multiplier = .35 if night_drive else .32
			if night_drive: material.albedo_color = Color("#656e69")
		if luminous:
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.albedo_color = Color("#493c32")
		elif finish in ["L02","L04"]:
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.albedo_texture = null
			material.albedo_color = Color("#d6a266") if finish == "L02" else Color("#e0924d")
			if id == "dashboard" and night_drive and finish == "L04":
				# This surface contains only the two fixed needles from the cinematic mesh.
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.albedo_color.a = 0.0
		RenderMaterials.set_surface_override(part, slot, material)
	return part


func _build_dash() -> void:
	var dash := Node3D.new()
	dash.name = "Dash"
	camera.add_child(dash)
	_wheel = build_cabin(dash, true)
	_speed_needle = _gauge_needle(dash, -.057)
	_tach_needle = _gauge_needle(dash, .067)
	_mirror.name = "RearView"
	_mirror.size = Vector2i(296, 116)
	_mirror.world_3d = get_world_3d()
	_mirror.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_mirror)
	_rear.name = "RearCamera"
	_rear.keep_aspect = Camera3D.KEEP_WIDTH
	_rear.fov = 88.0
	_rear.far = 125.0
	_rear.environment = camera.environment
	_rear.set_cull_mask_value(CABIN_LAYER, false)
	_mirror.add_child(_rear)
	_rear.make_current()

	var feed := ShaderMaterial.new()
	feed.shader = MIRROR
	feed.set_shader_parameter("rear_view", _mirror.get_texture())
	var shell := CABIN.new()
	shell.name = "CabinShell"
	dash.add_child(shell)
	shell.build(feed)
	for mesh: MeshInstance3D in dash.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = 1 << (CABIN_LAYER - 1)

	var cabin_light := OmniLight3D.new()
	cabin_light.name = "InstrumentLight"
	cabin_light.position = Vector3(-.24, .095, -.24)
	cabin_light.omni_range = 1.2
	cabin_light.light_color = Color("#becdc9")
	cabin_light.light_energy = .38
	cabin_light.light_cull_mask = 1 << (CABIN_LAYER - 1)
	dash.add_child(cabin_light)


func _gauge_needle(dash: Node3D, x: float) -> Node3D:
	var dial := MeshInstance3D.new()
	var face := CylinderMesh.new()
	face.top_radius = .0466
	face.bottom_radius = .0466
	face.height = .003
	face.radial_segments = 32
	dial.mesh = face
	var black := StandardMaterial3D.new()
	black.albedo_color = Color("#292722")
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dial.material_override = black
	dial.rotation.x = PI * .5
	dial.position = Vector3(x, -.178, -.617)
	dial.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dash.add_child(dial)

	var pivot := Node3D.new()
	pivot.position = Vector3(x, -.178, -.612)
	dash.add_child(pivot)
	var pointer := MeshInstance3D.new()
	var needle := CylinderMesh.new()
	needle.bottom_radius = .00145
	needle.top_radius = .00046
	needle.height = .0357
	needle.radial_segments = 4
	needle.rings = 1
	pointer.mesh = needle
	var amber := StandardMaterial3D.new()
	amber.albedo_color = Color("#e8974f")
	amber.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pointer.material_override = amber
	pointer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pointer.position.y = needle.height * .5
	pivot.add_child(pointer)
	return pivot


func _build_lamps() -> void:
	_lamps.name = "Headlights"
	add_child(_lamps)
	for side: float in [-1.0, 1.0]:
		var headlight := SpotLight3D.new()
		headlight.position = Vector3(side * .66, .66, -1.85)
		headlight.rotation = Vector3(-.069, side * -.035, 0.0)
		headlight.light_energy = 4.8
		headlight.light_color = Color("#ffe9c5")
		headlight.spot_range = 105.0
		headlight.spot_angle = 24.0
		headlight.spot_attenuation = 1.34
		headlight.light_cull_mask = 1
		_lamps.add_child(headlight)
	var tail := SpotLight3D.new()
	tail.position = Vector3(0.0, .7, 1.8)
	tail.rotation.y = PI
	tail.light_color = Color("#b24436")
	tail.light_energy = 1.45
	tail.spot_range = 21.0
	tail.spot_angle = 57.0
	tail.light_cull_mask = 1 | (1 << (PURSUIT_LAYER - 1))
	_lamps.add_child(tail)


func _build_pursuit() -> void:
	for i in 6:
		var shade := OtherworldFigure.garage_shadow()
		shade.name = "Pursuer%d" % i
		shade.scale = Vector3.ONE * (0.92 + float(i % 3) * .07)
		shade.set_limb("Spine", Vector3(-15, 0, 0))
		add_child(shade)
		for mesh: MeshInstance3D in shade.find_children("*", "MeshInstance3D", true, false):
			mesh.layers = 1 << (PURSUIT_LAYER - 1)
		_shades.append(shade)


static func eye(d: Dictionary) -> Vector3:
	var s := float(d["distance"])
	return Vector3(CarChaseRules.world_x(d, s), EYE, -s) + Basis(Vector3.UP, heading(d)) * Vector3(-.31, 0.0, 0.0)


static func heading(d: Dictionary) -> float:
	var s := float(d["distance"])
	var before := CarChaseRules.world_x(d, s - 2.0)
	var after := CarChaseRules.world_x(d, s + 2.0)
	var drift := float(d.get("lateralSpeed", 0.0)) / maxf(float(d.get("speed", 0.0)), 9.0)
	return -atan((after - before) / 4.0 + drift * .65)


func update(d: Dictionary) -> void:
	if not _state.is_empty() and float(d["distance"]) < float(_state["distance"]) - 1.0:
		_impact = 0.0
		_previous_speed = float(d["speed"])
		_damage = int(d["hp"])
	if int(d["hp"]) < _damage:
		_impact = 1.0
	_damage = int(d["hp"])
	_state = d.duplicate()


func _process(dt: float) -> void:
	var s := float(_state["distance"])
	var speed := float(_state["speed"])
	var pace := speed / CarChaseRules.MAX_SPEED
	var slide := float(_state.get("lateralSpeed", 0.0))
	var dt_weight := 1.0 - exp(-9.0 * dt)
	_age += dt
	_impact = move_toward(_impact, 0.0, dt * 2.4)
	_pitch = lerpf(_pitch, clampf((speed - _previous_speed) * 1.0, -.05, .025), dt_weight)
	_roll = lerpf(_roll, slide * -.010, dt_weight)
	_previous_speed = speed
	var motion := 1.0 if shake_enabled else 0.0
	var position_in_road := eye(_state)
	var yaw := heading(_state)
	camera.position = position_in_road + Vector3(0.0, sin(s * 2.3) * .007 * pace * motion, 0.0)
	camera.rotation = Vector3(-.042 + motion * (_pitch + sin(_age * 48.0) * _impact * .032),
		lerp_angle(camera.rotation.y, yaw, dt_weight), motion * (_roll + sin(_age * 39.0) * _impact * .025))
	_wheel.rotation.z = GESTURES.wheel_rotation(float(_state.get("steering", 0.0)))
	_speed_needle.rotation.z = lerpf(2.17, -2.17, speed * 3.6 / 160.0)
	_tach_needle.rotation.z = lerpf(2.17, -2.17, .13 + pace * .59)
	_lamps.position = Vector3(CarChaseRules.world_x(_state, s), 0.0, -s)
	_lamps.rotation.y = camera.rotation.y
	_highway.update_lights(s)
	_update_mirror(s, position_in_road, dt)


func _update_mirror(s: float, at: Vector3, dt: float) -> void:
	var next_fork := int(_state.get("nextFork", 0))
	var branch := int(_state.get("branch", 0))
	var gap := CarChaseRules.shadow_gap(_state)
	var road_x := CarChaseRules.centre_at(s, next_fork, branch)
	_rear.global_position = to_global(at + Basis(Vector3.UP, camera.rotation.y) * CABIN.MIRROR_ORIGIN)
	# Aim down the road behind the door. Keep the mirror centred near the
	# shoulder rather than pivoting it towards the creatures as they approach.
	var aim := CarChaseRules.centre_at(s - 23.0, next_fork, branch) - .67
	_rear.look_at(to_global(Vector3(aim, 1.07, -s + 23.0)))
	for i in _shades.size():
		var shade := _shades[i]
		var lag := gap + float(i) * 2.85 + sin(_age * 2.15 + i * 1.8) * .65
		var behind := s - lag
		var centre := CarChaseRules.centre_at(behind, next_fork, branch)
		var spread := lerpf(1.55, 2.85, smoothstep(10.0, 35.0, lag))
		var x := centre + float(SHADE_OFFSETS[i]) * spread + sin(_age * 3.4 + i * 2.15) * .29
		shade.position = Vector3(x, .016, -behind)
		shade.rotation.y = -atan2(road_x - x, maxf(lag, 1.0))
		FigureGait.step(shade, minf(dt * (12.0 + 10.0 * float(_state["speed"]) / CarChaseRules.MAX_SPEED), 1.45), dt)
