extends Node3D
## Static highway scenery. Strips follow the same geometry as the authority;
## repetitive roadside fixtures share instanced meshes.

const FONT := preload("res://content/fonts/interface_font.tres")
const START := -100.0
const END := CarChaseRules.DISTANCE + 105.0
const WRONG_END := 82.0

var _asphalt: StandardMaterial3D
var _paint: StandardMaterial3D
var _steel: StandardMaterial3D
var _concrete: StandardMaterial3D
var _reflector: StandardMaterial3D
var _lamp_bulb: StandardMaterial3D
var _red: StandardMaterial3D
var _sign: StandardMaterial3D
var _batches: Dictionary = {}
var _street_lights: Array[SpotLight3D] = []


func _ready() -> void:
	_asphalt = ReferenceFinishes.world_material("D03", CampusData.tier).duplicate()
	_asphalt.roughness = 0.46
	_asphalt.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	_paint = _material("#a2a39a", "#55574f", 0.16)
	_steel = _material("#646d6d")
	_steel.metallic = 0.48
	_concrete = _material("#60615a")
	_reflector = _material("#ffcf83", "#ffb652", 0.5)
	_lamp_bulb = _material("#ffe0a2", "#ffc77a", 0.85)
	_red = _material("#8a2423", "#ff3527", 0.6)
	_sign = _material("#1e483d", "#204b3b", 0.42)
	_box(self, Vector3(0, -.38, -(START + END) * .5), Vector3(290, .45, END - START + 110), _material("#303330"))

	var from := START
	for i in CarChaseRules.FORKS.size():
		var nose := float(CarChaseRules.FORKS[i][0])
		var correct := int(CarChaseRules.FORKS[i][1])
		_main_road(from, nose, i)
		_ramp(nose, i, correct, nose + CarChaseRules.FORK_END)
		_ramp(nose, i, -correct, nose + WRONG_END)
		_signs(i)
		_wrong_exit(nose + WRONG_END, i, -correct)
		from = nose + CarChaseRules.FORK_END
	_main_road(from, END, CarChaseRules.FORKS.size())
	_entry_and_exit()
	_overpass(98.0, 0)
	_overpass(518.0, 2)
	for obstacle: Array in CarChaseRules.OBSTACLES:
		_obstacle(obstacle)
	_verges()
	_instance_fixtures()


func _main_road(from: float, to: float, index: int) -> void:
	var centre := CarChaseRules.approach_center.bind(index)
	var edge := func(s: float) -> float:
		return maxf(CarChaseRules.HALF_WIDTH, CarChaseRules.split_at(s, index) + CarChaseRules.RAMP_HALF) if index < CarChaseRules.FORKS.size() else CarChaseRules.HALF_WIDTH
	var left := func(s: float) -> float: return centre.call(s) - edge.call(s)
	var right := func(s: float) -> float: return centre.call(s) + edge.call(s)
	_strip(from, to, left, right, 0.0, _asphalt)
	_shoulder(from, to, left, -1)
	_shoulder(from, to, right, 1)

	var ordinary_end := to - 47.0 if index < CarChaseRules.FORKS.size() else to
	_dashes(from, ordinary_end, centre)
	if ordinary_end < to:
		for side: int in [-1, 1]:
			var lead := func(s: float) -> float: return centre.call(s) + side * (1.62 + CarChaseRules.split_at(s, index) * .29)
			_dashes(ordinary_end, to - 1.0, lead)
		var fill := func(s: float) -> float:
			return maxf(0.07, CarChaseRules.split_at(s, index) - CarChaseRules.RAMP_HALF + .23)
		var gore_left := func(s: float) -> float: return centre.call(s) - fill.call(s)
		var gore_right := func(s: float) -> float: return centre.call(s) + fill.call(s)
		_stripe(to - 24.0, to, gore_left, .12)
		_stripe(to - 24.0, to, gore_right, .12)
		for s in range(int(to) - 11, int(to), 3):
			var width: float = fill.call(float(s)) * 2.0
			_batch_box(Vector3(centre.call(float(s)), .017, -s), Vector3(width, .026, .21), _paint, .27)
		_batch_box(Vector3(centre.call(to), .51, -to - .85), Vector3(.7, 1.02, .82), _concrete)
		_batch_box(Vector3(centre.call(to), .48, -to - .41), Vector3(.54, .57, .035), _reflector)


func _ramp(from: float, index: int, side: int, to: float) -> void:
	var centre := CarChaseRules.ramp_center.bind(index, side)
	var left := func(s: float) -> float: return centre.call(s) - CarChaseRules.ramp_half(s, index, side)
	var right := func(s: float) -> float: return centre.call(s) + CarChaseRules.ramp_half(s, index, side)
	_strip(from, to, left, right, 0.0, _asphalt)
	_shoulder(from, to, left, -1)
	_shoulder(from, to, right, 1)
	_dashes(from + 7.0, to, centre)


func _shoulder(from: float, to: float, edge: Callable, side: int) -> void:
	var line := func(s: float) -> float: return edge.call(s) - side * .65
	_stripe(from, to, line, .13)
	var tip := func(s: float) -> Vector2: return Vector2(edge.call(s), .75)
	var foot := func(s: float) -> Vector2: return Vector2(edge.call(s) - side * .09, .56)
	_ribbon(from, to, foot, tip, _steel)
	for s in range(ceili(from / 5.0) * 5, int(to), 5):
		var x: float = edge.call(float(s))
		_batch_box(Vector3(x, .34, -s), Vector3(.10, .68, .13), _steel)
		var material := _reflector if side > 0 else _paint
		_batch_box(Vector3(x - side * .085, .77, -s), Vector3(.11, .13, .11), material)


func _dashes(from: float, to: float, centre: Callable) -> void:
	for s in range(ceili(from / 15.0) * 15, int(to), 15):
		_stripe(s, minf(s + 5.5, to), centre, .15)


func _stripe(from: float, to: float, line: Callable, width: float) -> void:
	_strip(from, to, func(s: float) -> float: return line.call(s) - width * .5,
		func(s: float) -> float: return line.call(s) + width * .5, .012, _paint)


func _strip(from: float, to: float, left: Callable, right: Callable, y: float, material: Material) -> void:
	_ribbon(from, to, func(s: float) -> Vector2: return Vector2(left.call(s), y),
		func(s: float) -> Vector2: return Vector2(right.call(s), y), material)


func _ribbon(from: float, to: float, left: Callable, right: Callable, material: Material) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := maxi(1, ceili((to - from) / 2.0))
	for i in rows:
		var s0 := lerpf(from, to, float(i) / rows)
		var s1 := lerpf(from, to, float(i + 1) / rows)
		var a: Vector2 = left.call(s0)
		var b: Vector2 = left.call(s1)
		var c: Vector2 = right.call(s1)
		var d: Vector2 = right.call(s0)
		for v: Vector3 in [Vector3(a.x, a.y, -s0), Vector3(b.x, b.y, -s1),
			Vector3(c.x, c.y, -s1), Vector3(a.x, a.y, -s0), Vector3(c.x, c.y, -s1), Vector3(d.x, d.y, -s0)]:
			tool.set_uv(Vector2(v.x, v.z) * 0.125)
			tool.add_vertex(v)
	tool.generate_normals()
	var mesh := tool.commit()
	# Road markings share one mesh per material instead of one draw per dash.
	if not _batches.has(material):
		_batches[material] = []
	_batches[material].append(mesh)


func _signs(index: int) -> void:
	var fork: Array = CarChaseRules.FORKS[index]
	var s := float(fork[0]) - 37.0
	var x := CarChaseRules.approach_center(s, index)
	for side: int in [-1, 1]:
		_box(self, Vector3(x + side * 7.0, 3.0, -s), Vector3(.28, 6.05, .35), _steel)
		_box(self, Vector3(x + side * 7.0, .27, -s), Vector3(.69, .54, .72), _concrete)
	_box(self, Vector3(x, 5.97, -s), Vector3(14.2, .28, .31), _steel)
	for side: int in [-1, 1]:
		var correct := side == int(fork[1])
		var board := Node3D.new()
		board.position = Vector3(x + side * 3.27, 4.63, -s + .22)
		add_child(board)
		_panel(board, 5.85, 2.23, _sign)
		var arrow := "↖" if side < 0 else "↗"
		if correct and index == 0:
			# The sign face is empty. A separate standard route shield is still on the post.
			_route_marker(x + side * 5.15, s + 1.0, "G42", "117")
		elif correct:
			_text(board, Vector3(0, .26, .116), "G42   沪蓉高速", .0092)
			_text(board, Vector3(0, -.52, .116), "外环方向   " + arrow, .007)
		elif index == 0:
			_text(board, Vector3(0, .18, .116), "逃离！", .015, "#f3d7b5", -.05)
			_text(board, Vector3(0, -.61, .116), arrow, .007)
		elif index == 1:
			_text(board, Vector3(-.22, .42, .116), "走这里  走这里", .009, "#f1cfb3", .045)
			_text(board, Vector3(.24, -.31, .116), "走这里 走这里 " + arrow, .0078, "#f1cfb3", -.075)
		else:
			_text(board, Vector3(0, .29, .116), "G24   出城", .010, "#e2e2d4")
			_text(board, Vector3(0, -.46, .116), "全线畅通   " + arrow, .007)


func _route_marker(x: float, s: float, route: String, km: String) -> void:
	var marker := Node3D.new()
	marker.position = Vector3(x, 1.43, -s)
	add_child(marker)
	_box(marker, Vector3(0, -.55, -.1), Vector3(.12, 1.74, .13), _steel)
	_panel(marker, 1.48, 1.34, _sign)
	_text(marker, Vector3(0, .26, .116), route, .007)
	_text(marker, Vector3(0, -.31, .116), km, .0052)


func _panel(parent: Node3D, width: float, height: float, face: Material) -> void:
	_box(parent, Vector3.ZERO, Vector3(width, height, .19), face)
	for side: int in [-1, 1]:
		_box(parent, Vector3(0, side * (height * .5 - .08), .1), Vector3(width - .08, .037, .022), _paint)
		_box(parent, Vector3(side * (width * .5 - .06), 0, .1), Vector3(.038, height - .13, .022), _paint)


func _text(parent: Node3D, at: Vector3, words: String, pixel: float, color := "#d9e0d5", angle := 0.0) -> void:
	var label := Label3D.new()
	label.text = words
	label.font = FONT
	label.font_size = 77
	label.outline_size = 0
	label.pixel_size = pixel
	label.modulate = Color(color)
	label.position = at
	label.rotation.z = angle
	parent.add_child(label)


func _wrong_exit(s: float, index: int, side: int) -> void:
	var x := CarChaseRules.ramp_center(s, index, side)
	for pillar: float in [-1.0, 1.0]:
		_batch_box(Vector3(x + pillar * 3.22, 1.84, -s), Vector3(.78, 3.68, .85), _concrete)
		_batch_box(Vector3(x + pillar * 3.22, 3.74, -s), Vector3(.95, .22, 1.0), _steel)
	for height: float in [.42, 1.22, 3.01]:
		_batch_box(Vector3(x, height, -s), Vector3(6.2, .14, .14), _steel)
	for bar in range(-10, 11):
		_batch_box(Vector3(x + bar * .28, 1.62, -s), Vector3(.073, 3.08, .082), _steel)
	var gate := Node3D.new()
	gate.position = Vector3(x, 3.52, -s + .2)
	add_child(gate)
	_panel(gate, 5.2, 1.10, _sign)
	_text(gate, Vector3(0, 0, .116), "武大附中", .011)
	for offset: float in [-2.9, 2.9]:
		_box(self, Vector3(x + offset, 2.68, -s + .25), Vector3(.24, .26, .18), _red)


func _entry_and_exit() -> void:
	_route_marker(CarChaseRules.approach_center(27.0, 0) + 5.1, 27.0, "G42", "116")
	var s := CarChaseRules.DISTANCE + 14.0
	var sign := Node3D.new()
	sign.position = Vector3(CarChaseRules.approach_center(s, CarChaseRules.FORKS.size()) + 5.5, 2.7, -s)
	add_child(sign)
	_box(sign, Vector3(0, -1.43, -.2), Vector3(.16, 2.55, .19), _steel)
	_panel(sign, 3.5, 1.4, _sign)
	_text(sign, Vector3(0, .24, .116), "G42   沪蓉高速", .0058)
	_text(sign, Vector3(0, -.30, .116), "外环方向", .0052)


func _obstacle(spec: Array) -> void:
	var s := float(spec[0])
	var x := CarChaseRules.centre_at(s, CarChaseRules.FORKS.size(), 0) + float(spec[1])
	var obstacle := Node3D.new()
	obstacle.position = Vector3(x, 0, -s)
	add_child(obstacle)
	var width := float(spec[2]) * 2.0
	var length := float(spec[3]) * 2.0
	match String(spec[4]):
		"car":
			var sedan := SchoolObjectModels.make("sedan", SchoolObjectModels.VEHICLE)
			if sedan.mesh != null:
				var bounds := sedan.mesh.get_aabb()
				sedan.scale = Vector3(width / bounds.size.x, 1.0, length / bounds.size.z)
				sedan.position = -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z) * sedan.scale
				obstacle.add_child(sedan)
			else:
				sedan.free()
				_box(obstacle, Vector3(0, .51, 0), Vector3(width, 1.0, length), _steel)
			for side: float in [-1, 1]:
				_box(obstacle, Vector3(side * width * .38, .60, length * .5 + .024), Vector3(.27, .12, .045), _red)
		"debris":
			for i in 3:
				var offset := (i - 1.0) * width * .235
				_box(obstacle, Vector3(offset, .25 + i * .04, offset), Vector3(width * .5, .5 + i * .08, length * .48), _concrete).rotation.y = .5 * (i - 1.0)
				_box(obstacle, Vector3(offset, .43, length * .44), Vector3(.23, .11, .06), _reflector)
		_:
			_box(obstacle, Vector3(0, .19, 0), Vector3(width, .38, length), _concrete)
			_box(obstacle, Vector3(0, .52, 0), Vector3(width, .53, length * .73), _steel)
			for i in 5:
				var offset := (i - 2.0) * width * .19
				_box(obstacle, Vector3(offset, .56, length * .373), Vector3(.22, .43, .024), _reflector).rotation.z = -.62
			for side: float in [-1, 1]:
				_box(obstacle, Vector3(side * width * .39, .87, .0), Vector3(.15, .19, .16), _lamp_bulb)


func _overpass(s: float, index: int) -> void:
	var x := CarChaseRules.approach_center(s, index)
	var weathered := ReferenceFinishes.world_material("D04", CampusData.tier)
	var plate := _material("#45494a")
	_batch_box(Vector3(x, 6.48, -s), Vector3(57.0, .61, 8.7), weathered)
	for d: float in [-3.75, 0.0, 3.75]:
		_batch_box(Vector3(x, 5.96, -s + d), Vector3(57.0, .66, .47), weathered)
	for side: float in [-1.0, 1.0]:
		_batch_box(Vector3(x, 7.08, -s + 4.23 * side), Vector3(57.0, .68, .19), weathered)
		_batch_box(Vector3(x + side * 7.05, 2.77, -s), Vector3(1.17, 5.55, 3.86), weathered)
		_batch_box(Vector3(x + side * 7.05, .27, -s + 2.0), Vector3(1.54, .55, .22), plate)
		for offset: float in [-.42, 0.0, .42]:
			_batch_box(Vector3(x + side * 7.05 + offset, .38, -s + 2.14), Vector3(.17, .33, .024), _reflector, -.27)


func _verges() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 420117
	var foliage := _material("#2e3936")
	var trunks := _material("#36332d")
	var crown := SphereMesh.new()
	crown.radial_segments = 7
	crown.rings = 4
	var trees: Array[Transform3D] = []
	var hills: Array[Transform3D] = []
	var ridge := _material("#333b3c")
	for side: int in [-1, 1]:
		for s in range(int(START), int(END), 17):
			var centre := CarChaseRules.centre_at(s, CarChaseRules.FORKS.size(), 0)
			var x := centre + side * rng.randf_range(22.0, 49.0)
			var height := rng.randf_range(5.0, 9.5)
			_batch_box(Vector3(x, height * .23, -s), Vector3(.30, height * .56, .32), trunks)
			var size := Vector3(height * .79, height * .88, height * .81)
			trees.append(Transform3D(Basis.from_scale(size), Vector3(x, height * .57, -s)))
			trees.append(Transform3D(Basis.from_scale(size * .73), Vector3(x + side, height * .69, -s - 1.65)))
		for s in range(int(START), int(END), 92):
			var size := Vector3(rng.randf_range(34, 84), rng.randf_range(16, 40), rng.randf_range(78, 119))
			hills.append(Transform3D(Basis.from_scale(size), Vector3(side * 73, -.7, -s)))
	_instances(crown, foliage, trees)
	var horizon := SphereMesh.new()
	horizon.radial_segments = 18
	horizon.rings = 8
	_instances(horizon, ridge, hills)
	for s: float in [5.0, 56.0, 114.0, 170.0, 245.0, 303.0, 356.0, 380.0, 458.0, 507.0, 567.0, 605.0, 685.0, 739.0, 795.0, 852.0]:
		var x := CarChaseRules.centre_at(s, CarChaseRules.FORKS.size(), 0)
		var side := 1 if int(s) % 2 == 0 else -1
		var pole := x + side * 6.1
		_batch_box(Vector3(pole, 3.59, -s), Vector3(.14, 7.18, .16), _steel)
		_batch_box(Vector3(pole - side * 1.22, 7.09, -s), Vector3(2.45, .12, .14), _steel)
		_batch_box(Vector3(pole - side * 2.35, 7.01, -s), Vector3(.42, .094, .64), _lamp_bulb)
		var light := SpotLight3D.new()
		light.position = Vector3(pole - side * 2.35, 6.92, -s)
		light.rotation.x = -PI / 2.0
		light.light_color = Color("#ffe2b9")
		light.light_energy = 1.2
		light.spot_range = 18.0
		light.spot_angle = 53.0
		light.visible = false
		add_child(light)
		_street_lights.append(light)


func update_lights(distance: float) -> void:
	for light in _street_lights:
		light.visible = absf(-light.position.z - distance) < 89.0


static func _material(color: String, glow := "#000000", energy := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color)
	mat.roughness = 0.74
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if energy > 0.0:
		mat.emission_enabled = true
		mat.emission = Color(glow)
		mat.emission_energy_multiplier = energy
	return mat


func _box(parent: Node3D, at: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


func _batch_box(at: Vector3, size: Vector3, material: Material, yaw := 0.0) -> void:
	if not _batches.has(material):
		_batches[material] = []
	_batches[material].append(Transform3D(Basis(Vector3.UP, yaw).scaled_local(size), at))


func _instance_fixtures() -> void:
	for material: Material in _batches:
		var transforms: Array[Transform3D] = []
		var strips := SurfaceTool.new()
		strips.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_strips := false
		for item: Variant in _batches[material]:
			if item is Transform3D:
				transforms.append(item)
			else:
				strips.append_from(item, 0, Transform3D.IDENTITY)
				has_strips = true
		if not transforms.is_empty():
			_instances(BoxMesh.new(), material, transforms)
		if has_strips:
			var instance := MeshInstance3D.new()
			instance.mesh = strips.commit()
			instance.material_override = material
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(instance)
	_batches.clear()


func _instances(mesh: Mesh, material: Material, transforms: Array[Transform3D]) -> void:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = transforms.size()
	for i in transforms.size():
		multi.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multi
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
