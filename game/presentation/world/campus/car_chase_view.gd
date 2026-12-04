class_name CarChaseView
extends Node3D
## First-person drive out of the school. The road, fork signs and pursuit read the chase state.

const STAGE_ORIGIN := Vector3(0, 400.0, 0)
const ROAD_W := 9.0
const EYE := 1.25

var _wheel: Node3D
var _steering := 0.0


var camera := Camera3D.new()


func _ready() -> void:
	camera.name = "DriverCamera"
	camera.fov = CameraMotion.FOV
	camera.near = .08
	camera.rotation.x = -.04
	camera.position.y = EYE
	add_child(camera)
	var length := CarChaseRules.DISTANCE + 60.0
	_box(Vector3(0, -0.05, -length * 0.5 + 20.0), Vector3(ROAD_W, 0.1, length + 40.0), Color(0.12, 0.12, 0.13))
	for side in [-1.0, 1.0]:
		_box(Vector3(side * (ROAD_W * 0.5 + 6.0), -0.06, -length * 0.5 + 20.0), Vector3(12.0, 0.1, length + 40.0), Color(0.05, 0.07, 0.05))
	var z := 0.0
	while z < length:
		_box(Vector3(0, 0.01, -z), Vector3(0.15, 0.02, 2.0), Color(0.85, 0.85, 0.8))
		for side: float in [-1.0, 1.0]:
			_box(Vector3(side * (ROAD_W * 0.5 + 0.3), 0.6, -z), Vector3(0.12, 1.2, 0.12), Color(0.8, 0.8, 0.75))
		z += 8.0
	for o: Array in CarChaseRules.OBSTACLES:
		var barrier := _box(Vector3(float(o[1]), 0.5, -float(o[0])), Vector3(2.2, 1.0, 0.5), Color(0.95, 0.45, 0.1))
		RenderMaterials.set_override(barrier, ReferenceFinishes.material("N08", CampusData.tier))
		_box(Vector3(float(o[1]), 0.75, -float(o[0]) + 0.26), Vector3(2.2, 0.18, 0.02), Color(0.95, 0.95, 0.9))
	for f: Array in CarChaseRules.FORKS:
		var right := int(f[1]) > 0
		for side: int in [-1, 1]:
			var good: bool = (side > 0) == right
			var sign := Label3D.new()
			sign.text = ("出城 →" if side > 0 else "← 出城") if good else ("回校 →" if side > 0 else "← 回校")
			sign.font_size = 96
			sign.pixel_size = 0.012
			sign.modulate = Color(0.95, 0.95, 0.9) if good else Color(0.95, 0.75, 0.7)
			sign.shaded = false
			sign.position = Vector3(side * 3.0, 2.6, -float(f[0]) + 25.0)
			add_child(sign)
	var finish := Label3D.new()
	finish.text = "武大附中 →  （已离开）"
	finish.font_size = 96
	finish.pixel_size = 0.014
	finish.shaded = false
	finish.position = Vector3(0, 3.0, -CarChaseRules.DISTANCE - 8.0)
	add_child(finish)
	_build_dash()
	var lamp := SpotLight3D.new()
	lamp.name = "Headlights"
	lamp.spot_range = 45.0
	lamp.spot_angle = 28.0
	lamp.light_energy = 3.0
	add_child(lamp)


## The dashboard follows the eye. Moving shades in the mirror report pursuit.
var _dash: Node3D
var _shades: Array[MeshInstance3D] = []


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
		if finish not in ["N02","N03","N04","P04","K04","L02","L04","K06"]: continue
		if id == "driver_rim" and finish in ["N02","N03"]:
			var graphite := ShaderMaterial.new()
			graphite.shader = preload("res://game/presentation/world/campus/cockpit_leather.gdshader")
			graphite.set_shader_parameter("hide_grain",surface.albedo_texture)
			if night_drive:
				# The escape scene has an additional night adaptation pass. The gauges spill
				# a little light across the wheel's lip after the surrounding road goes dark.
				graphite.set_shader_parameter("graphite", Color("#454945"))
				graphite.set_shader_parameter("sidelight", Color("#a3aaa0"))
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
			material.emission_energy_multiplier = .59 if night_drive else .32
			if night_drive: material.albedo_color = Color("#bbc1b9")
		if luminous:
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.albedo_color = Color("#493c32")
		elif finish in ["L02","L04"]:
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.albedo_texture = null
			material.albedo_color = Color("#d6a266") if finish == "L02" else Color("#e0924d")
		RenderMaterials.set_surface_override(part, slot, material)
	return part


func set_steering(value: float) -> void:
	_steering = clampf(value, -1.0, 1.0)
	if _wheel: _wheel.rotation.z = -deg_to_rad(24.0) * _steering


func _build_dash() -> void:
	_dash = Node3D.new()
	_dash.name = "Dash"
	camera.add_child(_dash)
	_wheel = build_cabin(_dash, true)
	var cabin_light := OmniLight3D.new()
	cabin_light.name = "InstrumentLight"
	cabin_light.position = Vector3(-.18, .17, -.19)
	cabin_light.omni_range = 1.2
	cabin_light.light_color = Color("#becdc9")
	cabin_light.light_energy = .13
	cabin_light.light_specular = .08
	cabin_light.shadow_enabled = false
	_dash.add_child(cabin_light)
	set_steering(_steering)
	var mirror := _box(Vector3(.15, .145, -.67), Vector3(.31, .076, .016), Color("#515b59"))
	RenderMaterials.set_override(mirror, ReferenceFinishes.material("L06", CampusData.tier))
	mirror.get_parent().remove_child(mirror)
	_dash.add_child(mirror)
	var shade := SphereMesh.new()
	shade.radius = .015
	shade.height = .042
	shade.radial_segments = 12
	shade.rings = 6
	var backing := ShaderMaterial.new()
	backing.shader = preload("res://game/presentation/world/campus/mirror_shadow.gdshader")
	backing.set_shader_parameter("darkness", ReferenceFinishes.material("O04",0).albedo_texture)
	var red_rim := ReferenceFinishes.material("O03",0)
	backing.set_shader_parameter("rim_profile", red_rim.albedo_texture)
	for i in 5:
		var sh := MeshInstance3D.new()
		sh.mesh = shade
		sh.position = Vector3(.15+float(i-2)*.052,.127,-.654)
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		RenderMaterials.set_override(sh, backing)
		var head := MeshInstance3D.new()
		head.mesh = shade
		head.position = Vector3(0,.023,.001)
		head.scale = Vector3(.54,.49,.5)
		RenderMaterials.set_override(head, backing)
		sh.add_child(head)
		sh.visible = false
		_dash.add_child(sh)
		_shades.append(sh)


## Which shadows show and how big, for a pursuit fraction (0..1): shade i shows above i·0.18 + 0.04.
static func shade_state(near: float, i: int, t: float) -> Dictionary:
	var k := 0.6 + near * 0.6 + sin(t * 7.0 + float(i) * 1.7) * 0.05
	return {"visible": near > float(i) * 0.18 + 0.04, "scale": Vector3(k, k * (1.0 + near * 0.4), 1.0)}


func _box(pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	RenderMaterials.set_override(mi, mat)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Where the driver's eye is for this chase state (local to this node).
static func eye(d: Dictionary) -> Vector3:
	return Vector3(float(d["x"]), EYE, -float(d["distance"]))


func update(d: Dictionary) -> void:
	camera.position = eye(d)
	if _dash != null:
		var near := float(d.get("pursuit", 0.0)) / CarChaseRules.PURSUIT_LIMIT
		var t := Time.get_ticks_msec() / 1000.0
		for i in _shades.size():
			var st := shade_state(near, i, t)
			_shades[i].visible = bool(st["visible"])
			_shades[i].scale = st["scale"]
	var lamp := get_node("Headlights") as SpotLight3D
	lamp.position = eye(d) + Vector3(0, -.53, -1.45)
